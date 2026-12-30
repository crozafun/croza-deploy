// Croza Deploy API — X Layer (196), Uniswap v4, Pons-style economics.
// The API never holds keys: it returns an unsigned tx for the user to sign (Privy).
// Env: CROZA_FACTORY (deployed CrozaFactory), XLAYER_RPC (default https://rpc.xlayer.tech)
import http from 'node:http';
import { createPublicClient, http as viemHttp, encodeFunctionData, parseEther, formatEther, isAddress, keccak256, toHex } from 'viem';

export const CHAIN = {
  id: 196, name: 'X Layer', nativeSymbol: 'OKB',
  rpc: process.env.XLAYER_RPC || 'https://rpc.xlayer.tech',
  explorer: 'https://www.okx.com/web3/explorer/xlayer',
  uniswapV4: {
    poolManager: '0x360E68faCcca8cA495c1B759Fd9EEe466db9FB32',
    positionManager: '0xcF1EAFC6928dC385A342E7C6491d371d2871458b',
    stateView: '0x76fd297e2d437cd7f76d50f01afe6160f86e9990',
    quoter: '0x8928074ca1b241d8ec02815881c1af11e8bc5219',
    universalRouter: '0x1cd182C94fcF42277B80DBB9060F88024809E61E',
    permit2: '0x000000000022D473030F116dDEE9F6B43aC78BA3',
    wokb: '0xe538905cf8410324e03A5A23C1c177a474D59b2b',
  },
};
export const FACTORY = process.env.CROZA_FACTORY || null;
export const LAUNCH_FEE_OKB = process.env.CROZA_LAUNCH_FEE_OKB || '0.02';
export const SUPPLY = '1000000000';

const factoryAbi = [
  { type: 'function', name: 'launch', stateMutability: 'payable',
    inputs: [{name:'name',type:'string'},{name:'symbol',type:'string'},{name:'additionalTaxBps',type:'uint16'},{name:'creatorFeeRecipient',type:'address'},{name:'salt',type:'bytes32'}],
    outputs: [{name:'token',type:'address'},{name:'tokenId',type:'uint256'}] },
  { type: 'function', name: 'predictToken', stateMutability: 'view',
    inputs: [{name:'creator',type:'address'},{name:'salt',type:'bytes32'},{name:'name',type:'string'},{name:'symbol',type:'string'}],
    outputs: [{name:'',type:'address'}] },
  { type: 'function', name: 'launchFee', stateMutability: 'view', inputs: [], outputs: [{name:'',type:'uint256'}] },
  { type: 'function', name: 'locker', stateMutability: 'view', inputs: [], outputs: [{name:'',type:'address'}] },
  { type: 'function', name: 'tokenIdOf', stateMutability: 'view', inputs: [{name:'',type:'address'}], outputs: [{name:'',type:'uint256'}] },
  { type: 'function', name: 'creatorOf', stateMutability: 'view', inputs: [{name:'',type:'address'}], outputs: [{name:'',type:'address'}] },
];

/// Base fee is exactly 1%: creator 0.7%, Croza 0.3%. Additional creator tax sits on top.
export function feeBreakdown(additionalTaxBps) {
  const tax = additionalTaxBps / 100; // additional creator tax, percent
  return {
    baseFeePercent: 1,
    baseCreatorPercent: 0.7,
    baseCrozaPercent: 0.3,
    additionalTaxBps,
    additionalCreatorTaxPercent: tax,
    traderPaysPercent: 1 + tax,
    creatorPercent: 0.7 + tax,
    crozaPercent: 0.3,
    poolFeePips: 10000 + additionalTaxBps * 100,
    exampleVolumeUsd10000: {
      creatorUsd: (0.7 + tax) * 100,
      crozaUsd: 30,
      totalFeeUsd: (1 + tax) * 100,
    },
  };
}

const client = createPublicClient({ transport: viemHttp(CHAIN.rpc) });

export async function preview({ name, symbol, additionalTaxBps, taxBps, creator, creatorFeeRecipient, salt }) {
  // Default is base-only (1% total). taxBps is a legacy alias for the additional creator tax.
  additionalTaxBps ??= taxBps ?? 0;
  if (!name || !symbol) throw Object.assign(new Error('name & symbol required'), { status: 400 });
  if (!Number.isInteger(additionalTaxBps) || additionalTaxBps < 0 || additionalTaxBps > 1000)
    throw Object.assign(new Error('additionalTaxBps 0..1000 (0-10%)'), { status: 400 });
  if (!isAddress(creator || '')) throw Object.assign(new Error('creator address required'), { status: 400 });
  const recipient = creatorFeeRecipient && isAddress(creatorFeeRecipient) ? creatorFeeRecipient : creator;
  const useSalt = salt && /^0x[0-9a-fA-F]{64}$/.test(salt) ? salt : keccak256(toHex(`${creator}:${name}:${symbol}:${Date.now()}`));
  const data = encodeFunctionData({ abi: factoryAbi, functionName: 'launch', args: [name, symbol, additionalTaxBps, recipient, useSalt] });
  const base = {
    chainId: CHAIN.id, chain: CHAIN.name, nativeSymbol: 'OKB',
    name, symbol, supply: SUPPLY, additionalTaxBps, creator, creatorFeeRecipient: recipient, salt: useSalt,
    launchFeeOkb: LAUNCH_FEE_OKB,
    initialLiquidity: 'single-sided token only, 0 OKB; buys add OKB into the LP position (like Pons)',
    pool: { pair: 'OKB/' + symbol, feePips: 10000 + additionalTaxBps * 100, tickSpacing: 200, hooks: '0x0000000000000000000000000000000000000000', lpLockedIn: 'CrozaLocker (no withdraw)' },
    fees: feeBreakdown(additionalTaxBps),
    signWith: 'Privy embedded wallet on X Layer (196); API never holds keys',
  };
  if (!FACTORY) {
    return { ...base, status: 'factory_not_deployed',
      note: 'CrozaFactory belum di-deploy ke X Layer. Preview fee valid; tx aktif setelah factory deploy (1x, Danz sign) + CROZA_FACTORY diisi.',
      tx: null, predictedToken: null, simulation: null };
  }
  const [predictedToken, launchFee] = await Promise.all([
    client.readContract({ address: FACTORY, abi: factoryAbi, functionName: 'predictToken', args: [creator, useSalt, name, symbol] }),
    client.readContract({ address: FACTORY, abi: factoryAbi, functionName: 'launchFee' }),
  ]);
  const tx = { to: FACTORY, data, value: launchFee.toString(), chainId: CHAIN.id };
  let simulation;
  try {
    const gas = await client.estimateGas({ account: creator, to: FACTORY, data, value: launchFee });
    simulation = { ok: true, gasEstimate: gas.toString(), method: 'eth_estimateGas (eth_call simulation)' };
  } catch (e) {
    simulation = { ok: false, error: String(e.shortMessage || e.message || e), method: 'eth_estimateGas (eth_call simulation)' };
  }
  return { ...base, status: 'ready', launchFeeOkb: formatEther(launchFee), predictedToken, tx, simulation };
}

const server = http.createServer(async (req, res) => {
  const send = (code, obj) => { res.writeHead(code, { 'Content-Type': 'application/json', 'Access-Control-Allow-Origin': '*' }); res.end(JSON.stringify(obj, null, 2)); };
  try {
    const url = new URL(req.url, 'http://x');
    if (req.method === 'GET' && url.pathname === '/api/config')
      return send(200, { ...CHAIN, factory: FACTORY, factoryDeployed: !!FACTORY, launchFeeOkb: LAUNCH_FEE_OKB, supply: SUPPLY, baseFee: { totalPercent: 1, creatorPercent: 0.7, crozaPercent: 0.3 }, defaultAdditionalTaxBps: 0, maxAdditionalTaxBps: 1000 });
    if (req.method === 'POST' && (url.pathname === '/api/deploy/preview' || url.pathname === '/api/deploy/simulate')) {
      let body = ''; for await (const c of req) body += c;
      return send(200, await preview(JSON.parse(body || '{}')));
    }
    if (req.method === 'GET' && url.pathname.startsWith('/api/token/')) {
      const token = url.pathname.split('/').pop();
      if (!FACTORY) return send(409, { error: 'factory_not_deployed' });
      if (!isAddress(token)) return send(400, { error: 'bad address' });
      const [tokenId, creator] = await Promise.all([
        client.readContract({ address: FACTORY, abi: factoryAbi, functionName: 'tokenIdOf', args: [token] }),
        client.readContract({ address: FACTORY, abi: factoryAbi, functionName: 'creatorOf', args: [token] }),
      ]);
      return send(200, { token, tokenId: tokenId.toString(), creator, chainId: CHAIN.id });
    }
    return send(404, { error: 'not found', routes: ['GET /api/config', 'POST /api/deploy/preview', 'POST /api/deploy/simulate', 'GET /api/token/:address'] });
  } catch (e) { return send(e.status || 500, { error: String(e.message || e) }); }
});
if (import.meta.url === `file://${process.argv[1]}`) server.listen(process.env.PORT || 8787, () => console.log('Croza Deploy API on :' + (process.env.PORT || 8787)));
export default server;

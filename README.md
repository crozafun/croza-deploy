<div align="center">

<img src="assets/banner.png" alt="Croza Deploy" width="100%" />

### One transaction from token to live Uniswap v4 pool.

**Croza Deploy — a launchpad of our own on X Layer.**

![X Layer](https://img.shields.io/badge/X_Layer-196-ff6b00?style=flat-square)
![Uniswap v4](https://img.shields.io/badge/Uniswap-v4-ff007a?style=flat-square)
![Solidity](https://img.shields.io/badge/Solidity-0.8.26-38bdf8?style=flat-square)
![Hooks](https://img.shields.io/badge/hooks-none-a3e635?style=flat-square)
![Keys](https://img.shields.io/badge/API-never_holds_a_key-f5c542?style=flat-square)

**[Terminal repo](https://github.com/crozafun/croza-site)** · **[Croza profile](https://github.com/crozafun)**

<img src="assets/logo.png" alt="Croza cloud mascot" width="120" />

</div>

---

`CrozaFactory.launch()` does everything in a single transaction, signed by the creator's own wallet. The API never holds a key — it previews, simulates, and returns an unsigned transaction; the user signs.

## How it works

| Step | What happens |
| --- | --- |
| **1. Deploy** | `CrozaToken` via CREATE2 — the contract address is predictable before launch |
| **2. Open the pool** | Uniswap v4 pool initialized against OKB |
| **3. Seed one-sided** | Full 1B supply minted into the pool; quote liquidity starts at **0 OKB**, buys fund the LP |
| **4. Lock forever** | LP position goes to `CrozaLocker`, which has no withdraw function. Liquidity cannot be rugged, by anyone |

No hooks. The economics match the launchpads people already understand, with a much smaller attack surface. Anti-snipe hooks and bundled dev buys are a possible phase two.

## Fees, exact

Every swap pays the pool fee, and the locked LP position collects it:

| Piece | Share |
| --- | --- |
| Base tax | 1% total: **0.7% creator, 0.3% Croza** |
| Extra creator tax | 0–10%, set by the creator at launch, permanent, **100% to the creator** |
| Launch fee | 0.02 OKB, once |

| Extra creator tax | Traders pay | Creator keeps | Croza keeps | On $10,000 volume |
| --- | --- | --- | --- | --- |
| **0% (default)** | 1% | 0.7% | 0.3% | creator $70 · Croza $30 |
| 2% | 3% | 2.7% | 0.3% | creator $270 · Croza $30 |
| 6% | 7% | 6.7% | 0.3% | creator $670 · Croza $30 |

## Contracts

`contracts/CrozaLaunch.sol` — Solidity 0.8.26, compiled with viaIR.

- **CrozaToken** — fixed 1B supply ERC20. No owner, no mint, no blacklist.
- **CrozaLocker** — holds LP positions forever. `collect()` is permissionless and splits fees automatically between creator and Croza.
- **CrozaFactory** — one-transaction launches with predictable addresses.

**Uniswap v4 on X Layer (196)**

| Contract | Address |
| --- | --- |
| PoolManager | `0x360E68faCcca8cA495c1B759Fd9EEe466db9FB32` |
| PositionManager | `0xcF1EAFC6928dC385A342E7C6491d371d2871458b` |
| Universal Router | `0x1cd182C94fcF42277B80DBB9060F88024809E61E` |
| WOKB | `0xe538905cf8410324e03A5A23C1c177a474D59b2b` |

RPC: `https://rpc.xlayer.tech`

## API

```bash
npm install
npm start          # port 8787
```

| Endpoint | What it does |
| --- | --- |
| `GET /api/config` | Chain, contracts, fee defaults |
| `POST /api/deploy/preview` | Fee preview, predicted contract address, unsigned transaction, simulation result |
| `POST /api/deploy/simulate` | Same payload, focused on the simulation |
| `GET /api/token/:address` | Token and pool state |

Preview body: `{ "name": "Cloud Cat", "symbol": "CCAT", "additionalTaxBps": 0, "creator": "0x..." }` — `additionalTaxBps` defaults to 0, the 1% base tax only.

Environment: `CROZA_FACTORY` (set after the factory is deployed), `XLAYER_RPC`, `CROZA_LAUNCH_FEE_OKB`. Before the factory is live, previews answer `factory_not_deployed` honestly while the fee maths stays exact.

## Tests

```bash
npm test
```

Fee-math tests cover the base split, extra tax, and volume examples.

## Honest status

| Status | What |
| --- | --- |
| ✅ Built | Contracts compiled, deploy API, fee-math tests |
| 🧪 Before mainnet | Full fork simulation of a launch, PositionManager action-encoding + Permit2 audit on X Layer, Croza fee wallet set at factory construction |
| 🪙 $CROZA | Coming soon — no official contract yet; anything trading under the name today is not us |

**Not yet deployed to mainnet.** Nothing here asks for a signature until the factory is live and verified.

## Related

- [croza-site](https://github.com/crozafun/croza-site) — the Croza terminal
- [crozafun](https://github.com/crozafun) — profile and overview

---

<div align="center">

**Croza** · your agent, above the weather ☁️

</div>

# 01 — The Problem

Concentrated liquidity provision on volatile pairs has two structural leaks. Harbor addresses both with one mechanism.

## Leak 1: impermanent loss concentrates in volatility windows

Loesch, Hindman, Welch & Bizri analyzed 17,000+ Uniswap v3 positions and found **~49.5% of LPs were net-unprofitable after fees** — fees failed to compensate for impermanent loss for roughly half of all positions ([arXiv:2111.09192](https://arxiv.org/abs/2111.09192)). Milionis, Moallemi, Roughgarden & Zhang formalized the structural reason as **loss-versus-rebalancing (LVR)**: an AMM cedes the rebalancing margin to arbitrageurs continuously, and the bleed scales with volatility ([arXiv:2208.06046](https://arxiv.org/abs/2208.06046)).

The practical shape of the problem: IL is not accrued uniformly. It concentrates in **short, violent windows** — e.g. Aug 5, 2024 (the yen-carry unwind), when ETH fell from ~$3,050 to an intraday trough near $2,150 in roughly a day ([BIS Bulletin 90](https://www.bis.org/publ/bisbull90.pdf)). A full-range LP's value scales with √(price ratio): that single move marked positions down ~16% against the benchmark while fees earned during the panic covered only a fraction.

## Leak 2: sheltered capital earns nothing

The defensive response — pulling liquidity in storms — is what sophisticated LPs already do manually. But manual defense has three failures:
1. **You have to be awake.** The Aug 5 crash began in Asian hours.
2. **Bots can be censored, fail, or get front-run**, and a keeper key is a trust assumption.
3. **Withdrawn capital sits idle**, earning zero while you wait out the storm.

## What the market already pays for

Active-liquidity managers (Arrakis, Gamma, Bunni before its shutdown) charged management/performance fees on billions of TVL for *partially* solving this with rebalancing and rehypothecation — proof that LPs pay for capital efficiency. None of them gate the position on a **cross-chain volatility signal with trustless execution**, and none make sheltered capital productive *as the defense itself*.

Harbor's claim: defense should be **autonomous, trustless, and yield-bearing**. That's the gap.

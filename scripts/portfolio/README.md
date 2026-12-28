# Portfolio screenshots

Repeatable portfolio set from a made-up demo profile (`demo-state.ts`, Thursday 17 Dec 2026, 3:40 PM). No real data.

```sh
npm run dev                                   # serves on :5173
node scripts/portfolio/capture.cjs portfolio/raw     # 8 phone shots, 1170 × 2532
node scripts/portfolio/render-cards.cjs portfolio    # card, list, folder
python3 scripts/portfolio/export.py portfolio        # JPGs in portfolio/prometheus
```

Shots run as the installed app: iPhone 14 safe areas, no browser bar, and an iPhone status bar drawn on top.

Median of 3 rounds, AOT, 2026-12-02.

| Rank | Library | Total | vs fastest | Failed tests |
|---|---|---|---|---|
| 1 | alien_signals | 2473.04 ms | 1.00× |  |
| 2 | orvo_core | 2889.77 ms | 1.17× |  |
| 3 | state_beacon | 3072.01 ms | 1.24× |  |
| 4 | solidart | 3742.04 ms | 1.51× |  |
| 5 | orvo_public | 4306.39 ms | 1.74× |  |
| 6 | zz_old_orvo_core | 7133.74 ms | 2.88× |  |
| 7 | mobx | 7943.21 ms | 3.21× |  |
| 8 | preact_signals | 9221.88 ms | 3.73× |  |
| 9 | signals_core | 9501.22 ms | 3.84× |  |
| 10 | zz_old_orvo_public | 11689.04 ms | 4.73× |  |

| Test | alien_signals | orvo_core | state_beacon | solidart | orvo_public | zz_old_orvo_core | mobx | preact_signals | signals_core | zz_old_orvo_public |
|---|---|---|---|---|---|---|---|---|---|---|
| avoidablePropagation | **95.95 ms** | 145.33 ms | 107.86 ms | 165.75 ms | 201.28 ms | 185.87 ms | 826.02 ms | 144.44 ms | 144.31 ms | 312.08 ms |
| broadPropagation | **171.19 ms** | 224.99 ms | 237.57 ms | 286.98 ms | 553.62 ms | 311.73 ms | 963.56 ms | 291.26 ms | 271.87 ms | 836.35 ms |
| deepPropagation | **73.18 ms** | 93.86 ms | 116.45 ms | 97.09 ms | 138.05 ms | 131.36 ms | 427.68 ms | 140.30 ms | 131.93 ms | 229.86 ms |
| diamond | **127.97 ms** | 160.05 ms | 163.83 ms | 220.08 ms | 245.82 ms | 235.65 ms | 575.36 ms | 210.26 ms | 209.09 ms | 445.95 ms |
| mux | **259.51 ms** | 325.69 ms | 309.71 ms | 347.79 ms | 463.02 ms | 389.82 ms | 641.37 ms | 314.37 ms | 308.19 ms | 617.16 ms |
| repeatedObservers | **19.01 ms** | 31.23 ms | 28.26 ms | 65.80 ms | 44.23 ms | 62.01 ms | 67.84 ms | 32.73 ms | 32.73 ms | 143.20 ms |
| triangle | **48.47 ms** | 57.60 ms | 61.94 ms | 72.83 ms | 80.89 ms | 79.29 ms | 187.99 ms | 74.92 ms | 73.57 ms | 145.38 ms |
| unstable | **33.86 ms** | 66.55 ms | 49.53 ms | 79.02 ms | 89.82 ms | 109.22 ms | 143.41 ms | 48.92 ms | 49.67 ms | 218.34 ms |
| molBench | **339.38 ms** | 342.91 ms | 344.95 ms | 353.13 ms | 354.74 ms | 351.64 ms | 365.90 ms | 345.22 ms | 344.68 ms | 366.62 ms |
| create_signals | 20.57 ms | 25.41 ms | **8.16 ms** | 68.65 ms | 19.78 ms | 22.32 ms | 30.91 ms | 19.93 ms | 17.98 ms | 19.62 ms |
| comp_0to1 | 8.55 ms | 17.52 ms | 10.98 ms | 25.62 ms | 9.78 ms | 12.39 ms | 18.36 ms | 13.77 ms | **6.35 ms** | 17.46 ms |
| comp_1to1 | 14.79 ms | 22.80 ms | 19.33 ms | 20.51 ms | **7.98 ms** | 14.20 ms | 23.72 ms | 12.30 ms | 20.91 ms | 11.52 ms |
| comp_2to1 | 17.18 ms | 12.11 ms | **4.60 ms** | 11.16 ms | 7.95 ms | 14.73 ms | 15.22 ms | 13.93 ms | 11.96 ms | 10.05 ms |
| comp_4to1 | 5.72 ms | 2.85 ms | **2.00 ms** | 9.94 ms | 5.99 ms | 5.97 ms | 8.57 ms | 15.05 ms | 3.23 ms | 2.97 ms |
| comp_1000to1 | 3 µs | 4 µs | **2 µs** | 17 µs | **2 µs** | 40 µs | 12 µs | 5 µs | 4 µs | 3 µs |
| comp_1to2 | 16.79 ms | 11.07 ms | 11.96 ms | 20.67 ms | **7.63 ms** | 11.80 ms | 17.44 ms | 15.54 ms | 12.52 ms | 12.24 ms |
| comp_1to4 | 15.61 ms | **9.63 ms** | 10.54 ms | 24.00 ms | 10.76 ms | 30.36 ms | 16.43 ms | 19.48 ms | 11.18 ms | 15.63 ms |
| comp_1to8 | **4.01 ms** | 5.70 ms | 4.24 ms | 19.27 ms | 4.52 ms | 6.19 ms | 14.88 ms | 4.72 ms | 5.41 ms | 5.71 ms |
| comp_1to1000 | 2.60 ms | 2.96 ms | 3.45 ms | 13.06 ms | 3.90 ms | 4.00 ms | 10.94 ms | **2.56 ms** | 3.21 ms | 2.61 ms |
| update_1to1 | **2.71 ms** | 3.77 ms | 4.70 ms | 11.03 ms | 6.86 ms | 3.94 ms | 15.52 ms | 9.21 ms | 8.61 ms | 15.08 ms |
| update_2to1 | **1.35 ms** | 1.89 ms | 2.29 ms | 5.48 ms | 3.62 ms | 2.06 ms | 7.50 ms | 4.59 ms | 4.67 ms | 7.39 ms |
| update_4to1 | **668 µs** | 908 µs | 1.10 ms | 2.52 ms | 1.56 ms | 1.02 ms | 3.87 ms | 2.01 ms | 2.04 ms | 3.58 ms |
| update_1000to1 | **6 µs** | 9 µs | 11 µs | 25 µs | 15 µs | 10 µs | 37 µs | 20 µs | 20 µs | 39 µs |
| update_1to2 | **1.32 ms** | 1.88 ms | 2.16 ms | 5.45 ms | 3.24 ms | 2.13 ms | 8.01 ms | 4.45 ms | 4.61 ms | 7.57 ms |
| update_1to4 | **658 µs** | 979 µs | 1.06 ms | 2.87 ms | 1.63 ms | 2.13 ms | 3.83 ms | 2.22 ms | 2.32 ms | 3.78 ms |
| update_1to1000 | **22 µs** | 28 µs | 26 µs | 132 µs | 23 µs | 30 µs | 127 µs | 27 µs | 36 µs | 104 µs |
| cellx1000 (first: pass, last: pass) | **3.90 ms** | 5.42 ms | 6.27 ms | 6.33 ms | 16.84 ms | 8.81 ms | 20.75 ms | 7.04 ms | 6.11 ms | 51.57 ms |
| cellx2500 (first: pass, last: pass) | **11.01 ms** | 16.32 ms | 17.61 ms | 23.65 ms | 99.05 ms | 39.39 ms | 80.85 ms | 18.82 ms | 27.14 ms | 182.84 ms |
| cellx5000 (first: pass, last: pass) | **33.75 ms** | 84.65 ms | 59.96 ms | 94.35 ms | 235.98 ms | 110.50 ms | 188.67 ms | 70.45 ms | 86.91 ms | 429.88 ms |
| 10x5 - 2 sources - read 20.0% (simple, sum: pass, count: pass) | **164.76 ms** | 178.55 ms | 206.76 ms | 248.22 ms | 251.23 ms | 305.80 ms | 555.48 ms | 338.48 ms | 357.63 ms | 566.18 ms |
| 10x10 - 6 sources - dynamic - read 20.0% (dynamic, sum: pass, count: pass) | 125.92 ms | **121.15 ms** | 170.37 ms | 181.54 ms | 181.37 ms | 165.66 ms | 413.79 ms | 169.68 ms | 162.92 ms | 389.12 ms |
| 1000x12 - 4 sources - dynamic (large, sum: pass, count: pass) | **197.41 ms** | 271.82 ms | 304.44 ms | 358.14 ms | 361.87 ms | 2526.85 ms | 589.00 ms | 3378.28 ms | 3271.48 ms | 3135.00 ms |
| 1000x5 - 25 sources (wide dense, sum: pass, count: pass) | 361.73 ms | **355.18 ms** | 426.20 ms | 505.23 ms | 470.60 ms | 1594.21 ms | 858.95 ms | 3025.15 ms | 3409.53 ms | 2576.55 ms |
| 5x500 - 3 sources (deep, sum: pass, count: pass) | **114.72 ms** | 120.42 ms | 155.60 ms | 150.21 ms | 173.47 ms | 135.28 ms | 342.49 ms | 141.21 ms | 177.21 ms | 385.30 ms |
| 100x15 - 6 sources - dynamic (very dynamic, sum: pass, count: pass) | 178.77 ms | **168.53 ms** | 218.08 ms | 245.49 ms | 249.27 ms | 257.32 ms | 498.74 ms | 330.51 ms | 321.19 ms | 522.31 ms |

Median of 3 rounds, AOT, 2026-12-03.

| Rank | Library | Total | vs fastest | Failed tests |
|---|---|---|---|---|
| 1 | alien_signals | 2355.56 ms | 1.00× |  |
| 2 | orvo_core | 2674.68 ms | 1.14× |  |
| 3 | state_beacon | 2944.02 ms | 1.25× |  |
| 4 | solidart | 3666.40 ms | 1.56× |  |
| 5 | orvo_public | 3789.09 ms | 1.61× |  |
| 6 | mobx | 7805.94 ms | 3.31× |  |
| 7 | signals_core | 8691.97 ms | 3.69× |  |
| 8 | preact_signals | 8879.85 ms | 3.77× |  |

| Test | alien_signals | orvo_core | state_beacon | solidart | orvo_public | mobx | signals_core | preact_signals |
|---|---|---|---|---|---|---|---|---|
| avoidablePropagation | **90.77 ms** | 125.39 ms | 107.23 ms | 164.32 ms | 168.45 ms | 817.77 ms | 136.40 ms | 143.30 ms |
| broadPropagation | **164.04 ms** | 194.31 ms | 234.15 ms | 272.16 ms | 406.53 ms | 929.64 ms | 268.82 ms | 288.76 ms |
| deepPropagation | **70.98 ms** | 85.46 ms | 116.03 ms | 95.94 ms | 120.94 ms | 428.85 ms | 130.75 ms | 139.43 ms |
| diamond | **122.70 ms** | 145.67 ms | 162.32 ms | 214.38 ms | 215.34 ms | 570.59 ms | 203.28 ms | 207.75 ms |
| mux | **255.19 ms** | 283.98 ms | 308.73 ms | 344.11 ms | 410.79 ms | 638.51 ms | 294.13 ms | 311.40 ms |
| repeatedObservers | **18.97 ms** | 30.73 ms | 27.96 ms | 61.99 ms | 42.87 ms | 67.87 ms | 31.63 ms | 31.86 ms |
| triangle | **48.24 ms** | 51.52 ms | 60.85 ms | 71.26 ms | 72.08 ms | 187.54 ms | 72.09 ms | 74.04 ms |
| unstable | **33.31 ms** | 44.08 ms | 48.23 ms | 77.87 ms | 65.76 ms | 142.36 ms | 48.69 ms | 48.59 ms |
| molBench | **337.55 ms** | 341.47 ms | 341.52 ms | 351.46 ms | 350.26 ms | 365.74 ms | 343.99 ms | 345.50 ms |
| create_signals | 20.61 ms | 21.12 ms | **8.49 ms** | 64.30 ms | 20.33 ms | 31.02 ms | 20.62 ms | 18.47 ms |
| comp_0to1 | 7.70 ms | 10.67 ms | 10.92 ms | 24.65 ms | 9.80 ms | 17.79 ms | **4.20 ms** | 12.71 ms |
| comp_1to1 | 16.37 ms | 28.88 ms | 16.39 ms | 25.90 ms | **7.57 ms** | 21.40 ms | 17.39 ms | 11.61 ms |
| comp_2to1 | 17.06 ms | 7.88 ms | **5.07 ms** | 18.69 ms | 9.49 ms | 13.75 ms | 9.23 ms | 12.11 ms |
| comp_4to1 | 5.00 ms | 15.45 ms | **1.82 ms** | 10.95 ms | 6.29 ms | 4.98 ms | 5.99 ms | 14.24 ms |
| comp_1000to1 | **2 µs** | **2 µs** | **2 µs** | 25 µs | **2 µs** | 11 µs | 3 µs | **2 µs** |
| comp_1to2 | **3.51 ms** | 9.20 ms | 6.79 ms | 14.32 ms | 7.12 ms | 16.39 ms | 8.23 ms | 16.48 ms |
| comp_1to4 | 14.06 ms | 20.49 ms | 11.07 ms | 18.71 ms | **10.58 ms** | 16.10 ms | 12.56 ms | 14.65 ms |
| comp_1to8 | **3.01 ms** | 5.68 ms | 4.35 ms | 17.53 ms | 3.60 ms | 13.86 ms | 6.08 ms | 4.03 ms |
| comp_1to1000 | **2.30 ms** | 4.78 ms | 2.89 ms | 11.61 ms | 3.33 ms | 10.75 ms | 2.71 ms | 2.52 ms |
| update_1to1 | **2.26 ms** | 3.22 ms | 3.78 ms | 9.82 ms | 6.00 ms | 14.89 ms | 7.92 ms | 7.91 ms |
| update_2to1 | **1.12 ms** | 1.61 ms | 1.88 ms | 4.80 ms | 3.21 ms | 7.38 ms | 3.96 ms | 3.93 ms |
| update_4to1 | **559 µs** | 792 µs | 912 µs | 2.23 ms | 1.43 ms | 3.59 ms | 1.78 ms | 1.78 ms |
| update_1000to1 | **5 µs** | 8 µs | 9 µs | 23 µs | 14 µs | 35 µs | 18 µs | 18 µs |
| update_1to2 | **1.14 ms** | 1.65 ms | 1.88 ms | 4.79 ms | 2.99 ms | 7.40 ms | 3.93 ms | 3.99 ms |
| update_1to4 | **568 µs** | 803 µs | 948 µs | 2.41 ms | 1.49 ms | 3.69 ms | 1.97 ms | 1.99 ms |
| update_1to1000 | **18 µs** | 20 µs | 19 µs | 116 µs | 22 µs | 112 µs | 30 µs | 25 µs |
| cellx1000 (first: pass, last: pass) | **3.23 ms** | 4.13 ms | 5.31 ms | 5.77 ms | 12.78 ms | 14.15 ms | 5.01 ms | 5.63 ms |
| cellx2500 (first: pass, last: pass) | **8.30 ms** | 11.54 ms | 15.29 ms | 20.34 ms | 74.97 ms | 71.69 ms | 14.92 ms | 16.28 ms |
| cellx5000 (first: pass, last: pass) | **26.22 ms** | 43.93 ms | 45.88 ms | 90.54 ms | 193.32 ms | 177.95 ms | 57.21 ms | 64.52 ms |
| 10x5 - 2 sources - read 20.0% (simple, sum: pass, count: pass) | **152.36 ms** | 163.47 ms | 183.36 ms | 242.71 ms | 230.34 ms | 537.85 ms | 321.39 ms | 327.06 ms |
| 10x10 - 6 sources - dynamic - read 20.0% (dynamic, sum: pass, count: pass) | 116.68 ms | **116.12 ms** | 160.21 ms | 166.87 ms | 162.13 ms | 408.51 ms | 157.30 ms | 151.57 ms |
| 1000x12 - 4 sources - dynamic (large, sum: pass, count: pass) | **190.74 ms** | 268.16 ms | 304.60 ms | 359.38 ms | 340.31 ms | 578.50 ms | 3151.61 ms | 3287.90 ms |
| 1000x5 - 25 sources (wide dense, sum: pass, count: pass) | **336.38 ms** | 351.32 ms | 386.01 ms | 507.45 ms | 451.31 ms | 863.24 ms | 2915.86 ms | 2882.69 ms |
| 5x500 - 3 sources (deep, sum: pass, count: pass) | **112.88 ms** | 113.78 ms | 150.02 ms | 146.72 ms | 150.61 ms | 327.01 ms | 134.69 ms | 134.03 ms |
| 100x15 - 6 sources - dynamic (very dynamic, sum: pass, count: pass) | 171.75 ms | **167.35 ms** | 209.12 ms | 242.25 ms | 227.02 ms | 495.01 ms | 297.54 ms | 293.06 ms |

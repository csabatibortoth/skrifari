# Third-Party Notices

Skrifari includes or may distribute third-party software and materials. Each component remains subject to its own copyright and license terms. Preserve applicable license texts, copyright notices, and attribution requirements.

| Component                | Version                                                                                            | License / SPDX ID | Source                                      |
| ------------------------ | -------------------------------------------------------------------------------------------------- | ----------------- | ------------------------------------------- |
| Athena UI (athena-ui-js) | 2.13.0 (pin with ^2.13.0, update deliberately; copyright (c) 2018 Csaba Tóth; verified 2026-11-27) | MIT               | https://github.com/csabatibortoth/athena-ui |
| @fastify/cookie          | ^11                                                                                                | MIT               | https://github.com/fastify/fastify-cookie   |
| @fastify/static          | ^10                                                                                                | MIT               | https://github.com/fastify/fastify-static   |
| bullmq                   | ^6                                                                                                 | MIT               | https://github.com/taskforcesh/bullmq       |
| fastify                  | ^5                                                                                                 | MIT               | https://github.com/fastify/fastify          |
| ioredis                  | ^5                                                                                                 | MIT               | https://github.com/redis/ioredis            |
| mongoose                 | ^8                                                                                                 | MIT               | https://github.com/Automattic/mongoose      |
| vitest (dev only)        | ^5                                                                                                 | MIT               | https://github.com/vitest-dev/vitest        |
| eslint (dev only)        | ^9                                                                                                 | MIT               | https://github.com/eslint/eslint            |
| prettier (dev only)      | ^3                                                                                                 | MIT               | https://github.com/prettier/prettier        |

The licence texts of everything that ships (these components and what they depend on) are collected into `THIRD_PARTY_LICENSES.txt` in every release archive and container image (`scripts/third-party-licenses.mjs`, which stops on a licence it does not know). Athena UI's MIT licence and copyright notice are among them.

This file is informational and does not change the license terms of any third-party component. A test fails when a direct dependency is missing from this table; before each release audit fonts, icons, images, templates, and other bundled assets by hand.

## Licence audit (2026-11-24, M1)

`package-lock.json` was checked licence by licence. Everything that ships (runtime dependencies and Athena UI) is MIT, ISC, BSD-2/3-Clause, Apache-2.0, 0BSD or BlueOak-1.0.0 (glob, lru-cache, minipass, path-scurry: permissive, compatible with Apache-2.0).
MPL-2.0 (lightningcss, a dependency of the test runner) and Python-2.0 (argparse) appear only as development dependencies: they are not part of the container image or of a release. Re-run the check when the lock changes:
`node -e "const l=require('./package-lock.json');for(const [k,v] of Object.entries(l.packages))if(k&&v.license&&!/^(MIT|ISC|BSD-[23]-Clause|Apache-2.0|0BSD|BlueOak-1.0.0)$/.test(v.license))console.log(k,v.license,v.dev?'dev':'RUNTIME')"`.
The admin app contains no fonts, icons or images of its own; Athena UI's assets are MIT (its own).

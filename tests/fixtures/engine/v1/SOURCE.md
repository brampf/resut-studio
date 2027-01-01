# Engine contract fixtures

The 21 schemas match Resut Engine’s public `schemas/v1` at
[`6d1c2ea`](https://github.com/brampf/resut-engine/tree/6d1c2ea8d74cafda234cc6dbddec386e1e0f8a00/schemas/v1),
the schema baseline for Engine 0.4.0. That release added an optional model
license to five response schemas. The 21 public revision-1 schemas were
compared byte for byte with the Engine 0.5.0 release candidate on
2026-12-29 and the Engine 0.6.0 candidate at `4438be3` on 2026-12-30.
All matched. CLI, IPC and discovery remain at revision 1.

The 21 labelled fixture files are based on the earlier
[`bb9fe9f` pin](https://github.com/brampf/resut-engine/tree/bb9fe9fb4c619c94a1dcae49567a079cc765fba7/schemas/fixtures).
For the Engine 0.6 compatibility update, Studio refreshed `ipc-response.json`
from `4438be3` to include the `retired-installed-precision` case, first
published with Engine 0.5.0.
Studio recaptured two cases from the public CLI at `6d1c2ea`, reformatted
in the existing fixture format. `qwen-stopped-inventory` in
`model-operation-event.json` records `model list --events jsonl` with an
empty isolated cache and store. `qwen-incomplete` in `structured-error.json`
comes from `model inspect` with an empty pinned snapshot directory.
The mock uses this same fixture, including the complete diagnostic and
pinned download command.

Two public `generate --events jsonl` replays from `b25f8f7` retain all
events and relative times. Job identifiers, build hashes, the toolchain
string and the time origin use synthetic fixture values.

- `fixtures/qwen-cancel.jsonl` covers cancellation in eight events.
- `fixtures/z-image-switch.jsonl` covers a model switch through success
  in 18 events. It omits optional measurements and substitutes a fixture
  seed, output identifier and digest. No image is included.

See [S15 validation](../../../../docs/validation/S15-qwen-image.md).

```text
5fed468a7aa76060963eee6cc5336df7dea5a330edbeaddcedcb3cb6f05c800a  schemas/build-identity.schema.json
176c023ec5be87fec5bf4a9a8adefe209d91aa334096c9550a5abb8128bbd96d  schemas/capabilities.schema.json
d4ac0d51a18c8a5a849e5066a8263e291c0da2d397346bcc7e9e4f62cbcac467  schemas/client-hello.schema.json
075b607a53297929fbf241dc1aae05bf36be5da8c094e73aaaa1b3b045445c08  schemas/daemon-status.schema.json
eb6dbbe46f76c0e709004c44c7bcee7266d4b699a5c5d4729903b81028adb42e  schemas/daemon-transition.schema.json
5054ba072a8e6c227d80b66e163333b959b991aea6011358d1b420a6860585a8  schemas/evidence-bundle.schema.json
af36c4cc87838213c1f64be7bcafaff2d49427c33ef1ab7f0ba788a8dc5d7d70  schemas/generation-request.schema.json
ccf900e9645a07ed0847d2f570a4acc2f71929e9d26853e3823d100afdefad8c  schemas/generation-result.schema.json
e4388368a325a512b3d3ece72e470bf34d380faf2e50c9d00b64629780e0c854  schemas/ipc-request.schema.json
ebbf1cf2eb3a813510a17702a713c29136b231de6120b04125cf14ce8f4f6ad0  schemas/ipc-response.schema.json
16fd1e96605c223573fb2de36f5f0d4cf525757ee0a17bb6e37dd039f1298a07  schemas/job-event.schema.json
a068a61511abca9f1d730668cbf89a142a499e12f559e829efa3c14416a25ed3  schemas/job-snapshot.schema.json
a71c0622bdf4d2910685af436982df7f545915245bc36d66ce15e7378427f79a  schemas/job-submission.schema.json
b0875aa7f9a1aff167e623c4ca0b9e94bfc346e57eb5ff392960116c26daed03  schemas/job-transition.schema.json
0c4ca79084576b24e0ce3005ec255e5c476075cf5f4d10c67390ff7f61d4fb3d  schemas/model-download-plan.schema.json
9d67f24adf4dbba3bc20ad7d2e009dfd36854f46634085f26387e5c9152bef6d  schemas/model-download-result.schema.json
aeb9095f9d68ca2d0e227da10e793e9ead11d8a73ea71e50f10fd93d3a29472f  schemas/model-manifest.schema.json
35d5ed1beb8d297cb4f06b5266458cdd3633d9f3c9f38f0c14a721db4fba5db3  schemas/model-operation-event.schema.json
46721f2538fa8b887011235752617faba81a9b87a4931f2f7f2ca67d00f4df2d  schemas/model-transition.schema.json
a5a8ea1d8f3710d4ec8408d3877bbd23692470daf1334b843f29265c4b3ef37b  schemas/server-hello.schema.json
d0b8fc46ed2645ff8c3376eb33c070dafcb7d9842ea83f2dabf7a42d49b3bb21  schemas/structured-error.schema.json
077f7187f2de433f0e50b6e05499eed48c3455435aa18e1c4aec8ff3a4a420a9  fixtures/build-identity.json
cae21aee4f54bd9debe23a118205cfdfda93790d47e9fdf38f81bca147cf6b88  fixtures/capabilities.json
0e1c45bb7155539dc6ec50f70b41509cc711a8873f6b561b2ab5f36207989331  fixtures/client-hello.json
cd72fb482a6a24521519c65fe597a8c4205d267a7a0815f0d0c33d2c841fcf1d  fixtures/daemon-status.json
47c808c322ef5e30e339897e2ee3677a73e37d2fc9cc2cb1364275fadd06bb58  fixtures/daemon-transition.json
27d877c1dccbd31f9612753145b195dc3f73e65e3d22d1d30bbc2f0c315376e1  fixtures/evidence-bundle.json
b285872d9a8d107a3ca07710b172591c124e85711fdc798be8f7288a3db87319  fixtures/generation-request.json
6ec33056eef56b128f0d3b5f4c84d16bd5f76fed27825dd2388107dad45d6702  fixtures/generation-result.json
9ffb3b83eb4b9f558f8d45fc247cc0ab56e1da39e45c170773cb47f021111215  fixtures/ipc-request.json
2931e3aa8317317bfff4181050218ea88ce93dc71c7d1e0e966c081bd253b378  fixtures/ipc-response.json
811420375e42e2d0028fd29c337f1339080f61054382147358f85f4689fd9e0a  fixtures/job-event.json
972a1d0d2b009c530f2a48017d76eb78ea47331943fc9c99e8b000231b0d87a2  fixtures/job-snapshot.json
567ff3bdccc0211d7623cba431765574d13971ef6c78518673ff90ebc56d73e1  fixtures/job-submission.json
178a54bca549721d65fc6fee1f91ed82c1a540ebf5e37a267eb495abdb0f2171  fixtures/job-transition.json
72e4dc34f2ce6a956b7ba8aa2ad2d59a4c6c94190e4d61f12dd2c551a722485e  fixtures/model-download-plan.json
c46ab9f65c48a7d027a79ee583a14fae02d96001bafe5fe09102df3304f4b3f4  fixtures/model-download-result.json
70f625440da91d23ab97b8ad4cc587532c499d9d661e3438d9e4e2baf798ba07  fixtures/model-manifest.json
5cc77c10657b5685d54ca6314b9644c04dc27a3f8e195b50eb296ef7ac813e8a  fixtures/model-operation-event.json
a239c573e7a6614139fea2003de75994c0c0252143dfbe5cb314b8ebe5427a53  fixtures/model-transition.json
d772cc3a992f60a3059d89e19b76a505e0c30f3c749fc360e452aee07c80e10f  fixtures/qwen-cancel.jsonl
ea108c18da5fcb4d87b604cbc8e384a2d497430678c818fbdb300e142184b00d  fixtures/server-hello.json
5ac2bc9a51c1c63bd7f2fadbb032aa9bf8ef2b85fc6c89e430cf0387e12655bb  fixtures/structured-error.json
3995fc505e90148374471c64a571136919ed9cc0e9368e978d23e023de0334f0  fixtures/z-image-switch.jsonl
```

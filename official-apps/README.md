# Stock app inputs published by the parent project

The parent project published three decrypted copies of RayNeo's own iPhone app as GitHub releases. They contain no Cuckoo OS code and are not official source code. **The current build does not accept them:** it needs RayNeo AI 1.0.37 (557), and its checks also read 1.0.21 (1). Get those legally yourself; their hashes are in the [addon README](../ios-addon/README.md#which-rayneo-apps-it-runs-in). Only old releases use the versions below: `app/c11` to `app/c13` run in 1.0.7.

| Version | Release | File | Bytes | IPA SHA-256 |
|---|---|---|---|---|
| 1.0.7 (230) | [rayneo-ios-1.0.7-230](https://github.com/Turbo1123/Turbo-IO/releases/tag/rayneo-ios-1.0.7-230) | `RayNeo_AI_1.0.7_230_decrypted_unsigned_original.ipa` | 353,804,631 | `50df3954845e3bc2e34f9ba6def8c3837e9d1a6c232f36f3a975dd08152a3ff7` |
| 1.0.6 (218) | [rayneo-ios-1.0.6-218](https://github.com/Turbo1123/Turbo-IO/releases/tag/rayneo-ios-1.0.6-218) | `RayNeo_AI_1.0.6_218_decrypted_unsigned_original.ipa` | 353,545,727 | `f20d23c2e90c9f6effb73463491725d2a359af14b1afa1bc06cf68f61bf2a852` |
| 1.0.5 (201) | [rayneo-ios-1.0.5-201](https://github.com/Turbo1123/Turbo-IO/releases/tag/rayneo-ios-1.0.5-201) | `RayNeo_AI_1.0.5_201_decrypted_original.ipa` | 353,131,781 | `39d12aff8f2b312dc3b40ce784a444e52c536e61378434005255177548df966a` |

1.0.7 and 1.0.6 had every code signature, provisioning profile and store file removed. 1.0.5 keeps its App Store signing data. None of them is byte for byte the App Store package, and none is signed for you.

| Program file | 1.0.7, unsigned | 1.0.7, before the signature was removed | 1.0.6, unsigned | 1.0.6, before the signature was removed |
|---|---|---|---|---|
| `Runner` | `765715adebb3b6132a1870d9b500e861e028cdaecc2f6485296a428c1812e0b3` | `c416d939c90745b170027171844e3275faf5e502306746176375dee5837aadcf` | `d59823568be232b1742f7414a6ebae4718f053e1a251577808041b032306bd44` | not recorded |
| `App.framework/App` | `041dc97ad3a864ac322e92a49d3b1ebbd466d371dc427591b0b82c8c56b5090d` | `fd83c578708e929d732d06a97c2b8e3dd4dd665d0ec72ea16420fcbcca4bae3e` | `57d064491c46a21420fd73c969ebfb390707556861526e62db58633514caf884` | `50d91ba920f0cc9fa93255f5d0bb647fbc50a4b2a0e34b37c2696fbbdeda0845` |

The apps belong to RayNeo and the other rights holders. The license of this repository does not cover them, and nothing here implies RayNeo's approval. The audit reports and the script that removed the signatures are in git: `git show 2cf3edb4:official-apps/ios/1.0.7/sanitize.py`.

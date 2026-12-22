// The inspected host images (version/build/UUID) the packager may prepare. The native runtime checks the same
// images independently (HostCompatibility.h). Any other app, older versions included, is refused.
export const inspectedHosts = Object.freeze([
  // The 1.0.37 image: download-only without the packager's TIOHostProfile=ios1037 marker; with it, the full host
  // (package.mjs ios1037). The decrypted input carries a stale Apple signature, which macho-embed strips.
  Object.freeze({version:'1.0.37',build:'557',uuid:'539482cdeb3c3a17b4f2620f527df8a0',profile:'ios1037-download',downloadOnly:true,staleSignature:true}),
]);
export function inspectedHost(info, uuid) {
  if(info.CFBundleIdentifier!=='com.rayneo.venus.pub'||info.CFBundleExecutable!=='Runner')return null;
  return inspectedHosts.find(h=>h.version===info.CFBundleShortVersionString&&h.build===String(info.CFBundleVersion)&&h.uuid===uuid)??null;
}

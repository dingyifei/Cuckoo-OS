// The inspected host images (version/build/UUID) the packager may prepare. The native runtime checks the same
// images independently (HostCompatibility.h). Any other app, older versions included, is refused.
export const inspectedHosts = Object.freeze([
  // The 1.0.21 image: download-only (C19) without the packager's TIOHostProfile=ios1021
  // marker; with it, the full host (package.mjs ios1021). The decrypted input carries a
  // stale Apple signature, which macho-embed strips for both builds.
  Object.freeze({version:'1.0.21',build:'1',uuid:'74da0780dcf0384f9e841ac12f56cdf5',profile:'ios1021-download',downloadOnly:true,staleSignature:true}),
  // The 1.0.37 image: download-only without the marker TIOHostProfile=ios1037, with the same stale signature.
  Object.freeze({version:'1.0.37',build:'557',uuid:'539482cdeb3c3a17b4f2620f527df8a0',profile:'ios1037-download',downloadOnly:true,staleSignature:true}),
]);
export function inspectedHost(info, uuid) {
  if(info.CFBundleIdentifier!=='com.rayneo.venus.pub'||info.CFBundleExecutable!=='Runner')return null;
  return inspectedHosts.find(h=>h.version===info.CFBundleShortVersionString&&h.build===String(info.CFBundleVersion)&&h.uuid===uuid)??null;
}

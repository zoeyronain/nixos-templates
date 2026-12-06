# PCRE v1 (8.45, its final release). nixpkgs removed it as end-of-life, but Nim's
# `re` module (used by Nitter) only speaks the v1 API. Only Nitter links to it;
# it handles regexes from Nitter's own code, not arbitrary uploads.
{
  lib,
  stdenv,
  fetchurl,
}:
stdenv.mkDerivation (finalAttrs: {
  pname = "pcre";
  version = "8.45";

  src = fetchurl {
    url = "mirror://sourceforge/pcre/pcre/${finalAttrs.version}/pcre-${finalAttrs.version}.tar.bz2";
    sha256 = "1f7zichy6iimmkfrqdl575sdlm795cyc75szgg1vc2xvsbf6zbjd";
  };

  configureFlags = [
    "--enable-utf"
    "--enable-unicode-properties"
    "--disable-jit" # the nitter unit sets MemoryDenyWriteExecute; JIT pages would be refused
    "--disable-cpp"
    "--disable-static"
  ];

  doCheck = true;

  meta = {
    description = "Perl Compatible Regular Expressions, v1 (end of life)";
    homepage = "https://www.pcre.org/";
    license = lib.licenses.bsd3;
    platforms = lib.platforms.unix;
  };
})

# System fonts: what the CachyOS install had (it had `all-repository-fonts`, 191 font
# packages), as far as nixpkgs ships it. Listed 2026-12-19 from CachyOS's pacman database.
#
# Not packaged in nixpkgs, so not here:
#   - Input (ttf-input, licensed): copied by hand to ~/.local/share/fonts/ttf-input, and
#     carried by scripts/migrate-to-samsung.sh.
#   - mikhak, sazanami, indic-otf, awesome-terminal-fonts, opendesktop-fonts, noto-fonts-extra,
#     the old xorg bitmap fonts (misc, 75dpi, 100dpi, type1), M+ Nerd Font.
# Nerd Font variants are one package each in nixpkgs (`nerd-fonts.<name>`).
{
  flake.modules.nixos.desktop = {pkgs, ...}: let
    nerd = with pkgs.nerd-fonts; [
      _0xproto
      _3270
      agave
      anonymice
      arimo
      aurulent-sans-mono
      bigblue-terminal
      bitstream-vera-sans-mono
      blex-mono
      caskaydia-cove
      caskaydia-mono
      code-new-roman
      comic-shanns-mono
      commit-mono
      cousine
      d2coding
      daddy-time-mono
      dejavu-sans-mono
      droid-sans-mono
      envy-code-r
      fantasque-sans-mono
      fira-code
      fira-mono
      geist-mono
      go-mono
      hack
      hasklug
      heavy-data
      hurmit
      im-writing
      inconsolata
      inconsolata-go
      inconsolata-lgc
      intone-mono
      iosevka
      iosevka-term
      jetbrains-mono
      lekton
      liberation
      lilex
      martian-mono
      meslo-lg
      monaspace
      monofur
      monoid
      mononoki
      noto
      open-dyslexic
      overpass
      profont
      proggy-clean-tt
      roboto-mono
      sauce-code-pro
      shure-tech-mono
      space-mono
      symbols-only
      terminess-ttf
      tinos
      ubuntu
      ubuntu-mono
      victor-mono
    ];

    # Iosevka, and the variants CachyOS had (aile, etoile, slab, curly, curly slab, ss01-ss18).
    iosevkaVariants = map (variant: pkgs.iosevka-bin.override {inherit variant;}) (
      ["Aile" "Etoile" "Slab" "Curly" "CurlySlab"]
      ++ map (n: "SS${
        if n < 10
        then "0"
        else ""
      }${toString n}") (builtins.genList (i: i + 1) 18)
    );
  in {
    fonts.packages =
      (with pkgs; [
        # Noto (base, CJK, emoji) and Source Han
        noto-fonts
        noto-fonts-cjk-sans
        noto-fonts-cjk-serif
        noto-fonts-color-emoji
        noto-fonts-lgc-plus
        source-han-sans
        source-han-serif
        # Adobe, Google, GNOME
        source-code-pro
        source-sans
        source-serif
        adwaita-fonts
        cantarell-fonts
        inter
        roboto
        roboto-mono
        open-sans
        lato
        # Programming
        jetbrains-mono
        cascadia-code
        fira
        fira-mono
        fira-code
        hack-font
        ibm-plex
        inconsolata
        fantasque-sans-mono
        monaspace
        monoid
        victor-mono
        anonymousPro
        terminus_font
        iosevka-bin
        # Text, serif, math
        cormorant
        crimson
        crimson-pro
        junicode
        libertinus
        libertine
        lmodern
        lmmath
        gyre-fonts
        freefont_ttf
        # Metric-compatible and system defaults
        dejavu_fonts
        liberation_ttf
        ttf-bitstream-vera
        carlito
        caladea
        corefonts
        ubuntu-classic
        ubuntu-sans
        overpass
        atkinson-hyperlegible
        lexend
        # Icons and symbols
        font-awesome
        powerline-fonts
        # Asian and other scripts
        ipaexfont
        ipafont
        ipamjfont
        arphic-ukai
        arphic-uming
        baekmuk-ttf
        wqy_microhei
        wqy_zenhei
        sarasa-gothic
        hannom
        khmeros
        scheherazade-new
        tibetan-machine
        eurofurence
      ])
      ++ nerd
      ++ iosevkaVariants;
  };
}

# yt-dlp (video downloads), with ffmpeg to join and convert, and deno, which yt-dlp
# needs to run YouTube's player scripts. All three are also commands of their own.
{
  flake.modules.homeManager.desktop = {pkgs, ...}: {
    home.packages = with pkgs; [
      yt-dlp
      ffmpeg
      deno
    ];
  };
}

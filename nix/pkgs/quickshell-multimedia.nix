# Quickshell with Qt Multimedia, for kirin's video wallpapers and its
# viewer: the QtMultimedia QML module and its plugins (FFmpeg backend,
# hardware decoding through VA-API) on the paths Quickshell reads, plus
# extra QML modules (kirin's Kirin.Video), and image formats beyond Qt's
# own (JPEG, PNG, GIF, BMP): WebP, TIFF (qtimageformats), HEIC, AVIF, JPEG
# XL, cameras' RAW, PSD… (KDE's kimageformats). A wrapper, so Quickshell
# itself isn't rebuilt.
{
  lib,
  symlinkJoin,
  makeWrapper,
  quickshell,
  qt6,
  kdePackages,
  # Packages with lib/qt-6/qml.
  extraQmlModules ? [ ],
}:
symlinkJoin {
  name = "quickshell-multimedia-${quickshell.version}";
  paths = [ quickshell ];
  nativeBuildInputs = [ makeWrapper ];
  postBuild = ''
    for bin in qs quickshell; do
      wrapProgram $out/bin/$bin \
        --prefix QML_IMPORT_PATH : ${
          lib.concatMapStringsSep ":" (p: "${p}/lib/qt-6/qml") ([ qt6.qtmultimedia ] ++ extraQmlModules)
        } \
        --prefix QT_PLUGIN_PATH : ${
          lib.concatMapStringsSep ":" (p: "${p}/lib/qt-6/plugins") [
            qt6.qtmultimedia
            qt6.qtimageformats
            kdePackages.kimageformats
          ]
        }
    done
  '';
  inherit (quickshell) meta;
}

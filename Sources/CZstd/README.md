# CZstd : le décodeur Zstandard

Codex compresse ses vieux journaux en `.jsonl.zst`, et macOS ne donne pas aux apps de quoi les ouvrir. Ce dossier embarque le décodeur officiel de Zstandard, décodage seul, compilé avec l'app : rien n'est téléchargé à la fabrication.

- Source : [facebook/zstd](https://github.com/facebook/zstd), version étiquetée `v1.6.0` (publiée le 2026-11-23), archive `zstd-1.6.0.tar.gz` de la page des versions, SHA-256 `2ba599ae2a257976278e7e71e998433a387bfd18aa7b78678229fd5d84f5e9b8` (identique au fichier `.sha256` publié à côté).
- `zstddeclib.c` est fabriqué par le script de l'archive, sans changement : `python3 build/single_file_libs/combine.py -r lib -x legacy/zstd_legacy.h -o zstddeclib.c build/single_file_libs/zstddeclib-in.c`. SHA-256 `4cfed1bbf0c884e2974c6a1229f22f9ed9e9181254bae6208e3844c579437b6c`.
- `include/zstd.h` est `lib/zstd.h` de la même archive, sans changement. SHA-256 `cad5fadfeea9087daa99d72e9533810dc2dd7b96c6cf5efc4b4be0b49a307af2`.
- `include/zstd_errors.h` est `lib/zstd_errors.h` de la même archive (`zstd.h` l'inclut), sans changement. SHA-256 `66a8c3f71d12ea6e797e4f622f31f3f8f81c41b36f48cad4f5de7d8bfb6aac0a`.
- `LICENSE` est la licence BSD de l'archive, que Zstandard propose au choix avec la GPLv2 : Token Meter prend la BSD.

Pour changer de version : refaire ces trois fichiers depuis une nouvelle archive étiquetée, noter ici la version et les empreintes, puis relancer `tools/test.sh --filter Zstd`.

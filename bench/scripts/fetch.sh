# Downloads shared by the setup scripts. Read by them, not run by itself.
LIBRISPEECH=vendor/librispeech
DOWNLOADS=vendor/downloads
mkdir -p "$DOWNLOADS" models

# fetch URL FILE SHA256: downloads a file and refuses it if the contents differ.
fetch() {
  if [ -f "$2" ]; then return; fi
  echo "Downloading $(basename "$2")"
  nice -n 10 curl -fL --silent --show-error --retry 3 -o "$2.part" "$1"
  echo "$3  $2.part" | shasum -a 256 -c - >/dev/null
  mv "$2.part" "$2"
}

# fetch_librispeech PART SHA256: one part of LibriSpeech, unpacked.
fetch_librispeech() {
  if [ -d "$LIBRISPEECH/LibriSpeech/$1" ]; then return; fi
  fetch "https://www.openslr.org/resources/12/$1.tar.gz" "$DOWNLOADS/$1.tar.gz" "$2"
  # Unpacked next to its final place, so that a stop half-way is not mistaken
  # for a finished folder.
  mkdir -p "$LIBRISPEECH/LibriSpeech" "$LIBRISPEECH/unpacking"
  nice -n 10 tar -xzf "$DOWNLOADS/$1.tar.gz" -C "$LIBRISPEECH/unpacking"
  mv "$LIBRISPEECH/unpacking/LibriSpeech/$1" "$LIBRISPEECH/LibriSpeech/$1"
}

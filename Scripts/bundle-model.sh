#!/bin/bash
# Puts Cohere Transcribe 2.0 Nano into a built Voican.app, where packaged builds ship it.
# The package job in .github/workflows/build.yml runs it before signing.
#
# Usage:
#   Scripts/bundle-model.sh <path/to/Voican.app>   fetch the model into the app bundle
#   Scripts/bundle-model.sh --check                confirm the pins below match the app's sources
#
# A packaged build and an in-app download must hold the same files, so the values below
# mirror CohereNanoModelDownloader and ModelChoice. `--check` fails when they differ.
set -euo pipefail

REPO="FluidInference/cohere-transcribe-2.0-nano-coreml"
REVISION="79acae34e5ca9a7f6c21615788db8fd67305423e"
VARIANT="q8"
BUNDLE_FOLDER="cohere-transcribe-2.0-nano-q8"
COMPILED_MODELS=("cohere_encoder_v3.mlmodelc" "cohere_decoder_cache_external_v4.mlmodelc")
PLAIN_FILES=("vocab.json")

usage="usage: bundle-model.sh <path/to/Voican.app> | --check"
argument="${1:?$usage}"

if [ "$argument" = "--check" ]; then
    sources="$(cd "$(dirname "$0")/.." && pwd)/Voican"
    expect() {
        grep -Fq -- "$2" "$sources/$1" || { echo "$1 does not contain: $2" >&2; exit 1; }
    }
    expect CohereTranscriber.swift "static let repositoryPath = \"$REPO\""
    expect CohereTranscriber.swift "static let revision = \"$REVISION\""
    expect CohereTranscriber.swift "static let variantFolder = \"$VARIANT\""
    expect AppModels.swift "return \"$BUNDLE_FOLDER\""
    for name in "${COMPILED_MODELS[@]}" "${PLAIN_FILES[@]}"; do
        expect AppModels.swift "\"$name\","
    done
    echo "Bundled model pins match the app."
    exit 0
fi

if [ ! -d "$argument/Contents" ]; then
    echo "$argument is not an app bundle. $usage" >&2
    exit 1
fi
destination="$argument/Contents/Resources/models/$BUNDLE_FOLDER"
api="https://huggingface.co/api/models/$REPO/tree/$REVISION/$VARIANT"
listing="$(mktemp)"
trap 'rm -f "$listing"' EXIT

# One line per file: path, size, LFS sha256 ("-" for files stored in git), git blob id.
# The placeholder matters: `read` collapses an empty tab-separated field.
list_files='.[] | select(.type == "file") | [.path, .size, (.lfs.oid // "-"), .oid] | @tsv'

for model in "${COMPILED_MODELS[@]}"; do
    curl -fsSL --retry 3 "$api/$model?recursive=true" | jq -r "$list_files" >> "$listing"
done
for file in "${PLAIN_FILES[@]}"; do
    curl -fsSL --retry 3 "$api" \
        | jq -r --arg path "$VARIANT/$file" "[.[] | select(.path == \$path)] | $list_files" >> "$listing"
done

mkdir -p "$destination"
while IFS=$'\t' read -r path size lfs_sha256 git_blob_id; do
    target="$destination/${path#"$VARIANT"/}"
    mkdir -p "$(dirname "$target")"
    echo "Fetching $path ($size bytes)"
    curl -fsSL --retry 3 -o "$target" "https://huggingface.co/$REPO/resolve/$REVISION/$path"

    if [ "$lfs_sha256" != "-" ]; then
        actual="$(shasum -a 256 "$target" | cut -d ' ' -f 1)"
        expected="$lfs_sha256"
    else
        # A git blob id is the SHA-1 of a "blob <size>" header followed by the content.
        actual="$( (printf 'blob %s\0' "$size"; cat "$target") | shasum -a 1 | cut -d ' ' -f 1)"
        expected="$git_blob_id"
    fi
    if [ "$actual" != "$expected" ]; then
        echo "Checksum mismatch for $path: expected $expected, got $actual" >&2
        exit 1
    fi
done < "$listing"

for required in "${COMPILED_MODELS[@]}" "${PLAIN_FILES[@]}"; do
    if [ ! -e "$destination/$required" ]; then
        echo "Missing $required in $destination" >&2
        exit 1
    fi
done
echo "Model bundled at $destination"

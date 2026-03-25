#!/bin/bash

# This script automates the process of converting audio files from a source
# directory, splitting them by silence, and saving the resulting individual
# WAV samples into the current directory.
#
# It intelligently handles different source formats, converting them to a
# standard 24-bit, 44.1kHz WAV format before processing.
#
# Usage:
# ./process_samples.sh <directory-containing-audio-files>
#
# Example:
# ./process_samples.sh ./flac

set -euo pipefail

# --- CONFIGURATION ---
TARGET_SAMPLE_RATE=44100
TARGET_BIT_DEPTH=24
SILENCE_THRESHOLD="-40d"
SILENCE_DURATION="0.5"
AUDIO_THRESHOLD_DURATION="0.1"

# --- ARGUMENT VALIDATION ---
if [ "$#" -ne 1 ]; then
    echo "Usage: $0 <directory-containing-audio-files>"
    exit 1
fi

INPUT_DIR="$1"

if [ ! -d "$INPUT_DIR" ]; then
    echo "Error: Input directory '$INPUT_DIR' not found."
    exit 1
fi

# --- TOOL CHECK ---
command -v ffprobe >/dev/null 2>&1 || { echo >&2 "ERROR: ffmpeg/ffprobe is not installed. On macOS, run 'brew install ffmpeg'. Aborting."; exit 1; }
command -v sox >/dev/null 2>&1 || { echo >&2 "ERROR: sox is not installed. On macOS, run 'brew install sox'. Aborting."; exit 1; }

# --- PROCESSING LOOP ---
find "$INPUT_DIR" -maxdepth 1 -type f -print0 | while IFS= read -r -d '' source_file; do
    echo "--- Examining: $(basename "$source_file") ---"

    # 1. Check if the file is a valid audio file
    if ! ffprobe -v error -select_streams a:0 -show_entries stream=codec_type "$source_file" | grep -q 'codec_type='; then
        echo "  Skipping non-audio file."
        echo
        continue
    fi

    # Get audio properties
    format_info=$(ffprobe -v error -select_streams a:0 -show_entries stream=codec_name,sample_rate,bits_per_sample -of default=noprint_wrappers=1 "$source_file")
    codec_name=$(echo "$format_info" | grep 'codec_name' | cut -d= -f2)
    sample_rate=$(echo "$format_info" | grep 'sample_rate' | cut -d= -f2)
    bit_depth=$(echo "$format_info" | grep 'bits_per_sample' | cut -d= -f2)
    # For container formats like .wav, bits_per_sample can be 0, use bits_per_raw_sample
    if [ "$bit_depth" = "0" ] || [ -z "$bit_depth" ]; then
        bit_depth=$(ffprobe -v error -select_streams a:0 -show_entries stream=bits_per_raw_sample -of default=noprint_wrappers=1:nokey=1 "$source_file")
    fi


    # Sanitize base filename: remove extension and special characters
    base_filename=$(basename "$source_file")
    base_filename_noext="${base_filename%.*}"
    sanitized_basename=$(echo "$base_filename_noext" | sed 's/â„¢//g')
    
    # Path for the standardized WAV file we'll use for splitting
    processing_wav="./${sanitized_basename}.wav"

    # 2. Convert to standard format if necessary
    if [ "$codec_name" = "pcm_s24le" ] && [ "$sample_rate" = "$TARGET_SAMPLE_RATE" ] && [ "$bit_depth" = "$TARGET_BIT_DEPTH" ]; then
        echo "  File is already in target format. Copying for processing..."
        cp "$source_file" "$processing_wav"
    else
        echo "  Converting to ${TARGET_BIT_DEPTH}-bit/${TARGET_SAMPLE_RATE}Hz WAV format..."
        ffmpeg -i "$source_file" -y -c:a pcm_s${TARGET_BIT_DEPTH}le -ar $TARGET_SAMPLE_RATE "$processing_wav" > /dev/null 2>&1
    fi

    # 3. Split by silence
    echo "  Splitting samples by silence..."
    sox_output_prefix="./${sanitized_basename}_split_"
    sox "$processing_wav" "${sox_output_prefix}%03d.wav" \
        silence 1 ${AUDIO_THRESHOLD_DURATION} ${SILENCE_THRESHOLD} \
        1 ${SILENCE_DURATION} ${SILENCE_THRESHOLD} : newfile : restart

    # 4. Rename and move split files
    shopt -s nullglob
    split_files=("${sox_output_prefix}"*.wav)
    
    if [ ${#split_files[@]} -eq 0 ]; then
        echo "  No silence detected. Treating as a single sample."
        # If no splits happened, the main processing_wav is the single sample
        mv "$processing_wav" "./${sanitized_basename}-1.wav"
    else
        echo "  Renaming ${#split_files[@]} split samples..."
        count=1
        for f in "${split_files[@]}"; do
            mv "$f" "./${sanitized_basename}-${count}.wav"
            count=$((count + 1))
        done
        # 5. Remove the intermediate WAV file that was split
        rm "$processing_wav"
    fi
    echo "--- Done ---"
    echo
done

echo "Batch processing complete."
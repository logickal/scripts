#!/bin/zsh

# Convert all WAV files in the Recordings directory to FLAC
# Usage: ./convert-wav-to-flac.sh

cd "$(dirname "$0")/Recordings" || exit 1

# Check if ffmpeg is installed
if ! command -v ffmpeg &> /dev/null; then
    echo "Error: ffmpeg command not found. Install it with: brew install ffmpeg"
    exit 1
fi

# Count WAV files
wav_count=$(ls -1 *.wav 2>/dev/null | wc -l)

if [ "$wav_count" -eq 0 ]; then
    echo "No WAV files found in Recordings directory"
    exit 0
fi

echo "Found $wav_count WAV file(s) to convert..."
echo "This will convert WAV files to FLAC and delete the originals."
echo "Continue? (y/N): "
read -r response

if [[ ! "$response" =~ ^[Yy]$ ]]; then
    echo "Cancelled"
    exit 0
fi

# Convert each WAV file to FLAC
current=0
for wav_file in *.wav; do
    [ -f "$wav_file" ] || continue

    current=$((current + 1))
    flac_file="${wav_file%.wav}.flac"

    # Calculate overall progress (based on completed files)
    percent_overall=$(((current - 1) * 100 / wav_count))
    filled_overall=$((percent_overall / 5))
    empty_overall=$((20 - filled_overall))
    bar_overall=$(printf "%${filled_overall}s" | tr ' ' '=')
    spaces_overall=$(printf "%${empty_overall}s")

    # Get duration of the audio file in seconds
    duration=$(ffprobe -i "$wav_file" -show_entries format=duration -v quiet -of csv="p=0")
    duration_int=${duration%.*}  # Convert to integer

    # Create a temporary file for ffmpeg progress
    progress_file=$(mktemp)

    # Run ffmpeg with progress output
    ffmpeg -i "$wav_file" -c:a flac -compression_level 12 "$flac_file" -y -hide_banner -progress "$progress_file" -loglevel error &
    ffmpeg_pid=$!

    # Monitor progress
    while kill -0 $ffmpeg_pid 2>/dev/null; do
        if [ -f "$progress_file" ]; then
            # Extract out_time_ms from progress file
            out_time_ms=$(grep "out_time_ms" "$progress_file" | tail -1 | cut -d'=' -f2)

            if [ -n "$out_time_ms" ] && [ "$out_time_ms" != "N/A" ] && [ "$out_time_ms" -ge 0 ]; then
                # Convert microseconds to seconds
                out_time_sec=$((out_time_ms / 1000000))

                # Calculate file progress percentage
                if [ "$duration_int" -gt 0 ]; then
                    file_percent=$((out_time_sec * 100 / duration_int))
                    [ "$file_percent" -gt 100 ] && file_percent=100
                else
                    file_percent=0
                fi

                # Build file progress bar (smaller, 10 chars)
                file_filled=$((file_percent / 10))
                file_empty=$((10 - file_filled))
                file_bar=$(printf "%${file_filled}s" | tr ' ' '█')
                file_spaces=$(printf "%${file_empty}s" | tr ' ' '░')

                # Display combined progress
                printf "\r[%s%s] %3d%% (%d/%d) Converting: %-30s [%s%s] %3d%%" \
                    "$bar_overall" "$spaces_overall" "$percent_overall" "$current" "$wav_count" \
                    "${wav_file:0:30}" "$file_bar" "$file_spaces" "$file_percent"
            fi
        fi
        sleep 0.1
    done

    # Wait for ffmpeg to complete and get exit status
    wait $ffmpeg_pid
    ffmpeg_status=$?
    rm -f "$progress_file"

    # Calculate overall progress after conversion (including this file)
    percent_after=$((current * 100 / wav_count))
    filled_after=$((percent_after / 5))
    empty_after=$((20 - filled_after))
    bar_after=$(printf "%${filled_after}s" | tr ' ' '=')
    spaces_after=$(printf "%${empty_after}s")

    if [ $ffmpeg_status -eq 0 ]; then
        printf "\r[%s%s] %3d%% (%d/%d) ✓ %s -> %s\n" "$bar_after" "$spaces_after" "$percent_after" "$current" "$wav_count" "$wav_file" "$flac_file"
        rm "$wav_file"
    else
        printf "\r[%s%s] %3d%% (%d/%d) ✗ Failed: %s\n" "$bar_after" "$spaces_after" "$percent_after" "$current" "$wav_count" "$wav_file"
    fi
done

echo ""

echo "Conversion complete!"

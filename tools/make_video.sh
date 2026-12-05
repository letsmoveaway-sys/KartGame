#!/bin/sh
# Records a short AI lap video of a track with Godot's movie writer and encodes it to mp4 (needs ffmpeg and xvfb-run on Linux).
#   tools/make_video.sh <godot> <track index> <camera 0-3> <seconds> <out.mp4>
G=$1; T=$2; C=$3; S=$4; OUT=$5
FR=$((S*30))
KG_TRACK=$T KG_CAM=$C timeout 1500 xvfb-run -a -s "-screen 0 1280x720x24" "$G" --path "$(dirname "$0")/.." --rendering-driver opengl3 --resolution 1280x720 --write-movie /tmp/kg_lap_$$.avi --fixed-fps 30 --quit-after $FR -s res://tools/video_lap.gd >/dev/null 2>&1
ffmpeg -y -loglevel error -i /tmp/kg_lap_$$.avi -c:v libx264 -pix_fmt yuv420p -crf 23 "$OUT"

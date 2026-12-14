#!/usr/bin/env python3
"""Extract 32 dual-view (sky 16 + plant 16) ResNet18 summary features from JPEG/PNG images."""
import csv
import sys
from pathlib import Path

import torch
from PIL import Image
from torchvision.models import ResNet18_Weights, resnet18

if len(sys.argv) != 5:
    raise SystemExit("usage: extract_dual_features.py SAMPLE_ID SKY_IMG PLANT_IMG OUT_CSV")

sample_id, sky_path, plant_path, out_csv = sys.argv[1:]
weights = ResNet18_Weights.DEFAULT
preprocess = weights.transforms()
backbone = resnet18(weights=weights)
backbone.fc = torch.nn.Identity()
backbone.eval()


def stats_16(img_path):
    with Image.open(img_path) as im:
        x = preprocess(im.convert("RGB")).unsqueeze(0)
    with torch.no_grad():
        v = backbone(x).squeeze(0).numpy()
    s = [float(v.mean()), float(v.std()), float(v.min()), float(v.max())]
    return s * 4


sky_names = [f"sky_frame{i}_{s}" for i in range(4) for s in ("mean", "std", "min", "max")]
plant_names = [f"plant_frame{i}_{s}" for i in range(4) for s in ("mean", "std", "min", "max")]
feats = stats_16(sky_path) + stats_16(plant_path)

with Path(out_csv).open("w", newline="", encoding="utf-8") as f:
    w = csv.writer(f)
    w.writerow(["sample_id", *sky_names, *plant_names])
    w.writerow([sample_id, *feats])

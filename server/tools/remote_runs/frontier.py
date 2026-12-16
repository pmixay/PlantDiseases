"""ViT-B/14 server bundle (frontier). The baseline any frontier arm is compared with."""
EDITS = [
    (2, "TRAIN_MODE = 'combined'\nTRAIN_MODES = {", "TRAIN_MODE = 'frontier'\nTRAIN_MODES = {"),
]

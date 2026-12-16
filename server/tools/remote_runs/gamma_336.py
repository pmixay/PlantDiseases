"""ViT-S/14 at 336 px, server bundle only. Compare with the default run's gamma bundle."""
EDITS = [
    (2, "TRAIN_MODE = 'combined'\nTRAIN_MODES = {", "TRAIN_MODE = 'gamma'\nTRAIN_MODES = {"),
    (2, "'gamma':    {'hub_id': 'dinov2_vits14', 'img_size': 224,",
        "'gamma':    {'hub_id': 'dinov2_vits14', 'img_size': 336,"),
]

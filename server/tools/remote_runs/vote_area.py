"""Compare the area-weighted crop vote with the default run's gamma bundle.

Keep the frame at weight 1.0 and refit the server calibration in §6.
"""
EDITS = [
    (2, "TRAIN_MODE = 'combined'\nTRAIN_MODES = {", "TRAIN_MODE = 'gamma'\nTRAIN_MODES = {"),
    (2, "SERVE_VOTE = None", "SERVE_VOTE = {'rule': 'area_weighted_mean', 'frame_weight': 1.0}"),
]

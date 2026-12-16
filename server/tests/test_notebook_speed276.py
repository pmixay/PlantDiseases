"""Small deterministic probes of the actual KD dataset and export options."""
import multiprocessing
import subprocess
import sys
from pathlib import Path
from textwrap import dedent
from types import SimpleNamespace
from unittest.mock import Mock

import numpy as np
import pytest
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]


@pytest.fixture(scope="module")
def cells(tmp_path_factory):
    out = tmp_path_factory.mktemp("speed")
    tool = ROOT / ".claude/skills/houseplant-disease-ml/scripts/nbtool.py"
    subprocess.run([sys.executable, tool, "dump", out], cwd=ROOT, check=True)
    return [(out / n).read_text() for n in ("cell02_s1.py", "cell12_s5.py", "cell14_s6.py")]


class Resize:
    def __init__(self):
        self.calls = 0

    def __call__(self, im):
        self.calls += 1
        return im.resize((im.width, 8))


def dataset(cells, tmp_path, *, ram=40, width=11, train=True, context="fork"):
    src = cells[1]
    path = tmp_path / "img.png"
    Image.fromarray(np.arange(8 * width * 3, dtype=np.uint8).reshape(8, width, 3)).save(path)
    resize = Resize()
    ops = SimpleNamespace(resize=lambda im, size: im.resize((size, size)), center_crop=lambda im, _: im)
    crops = iter([1, 2, 1])

    def random_crop(im):
        left = next(crops)
        return im.crop((left, 0, left + 8, 8))

    ns = dict(_PILImage=Image, _mp=multiprocessing, MP_CONTEXT=context, STUDENT_IMG=4,
              IMG=8, EVAL_RESIZE_RATIO=1., machine_ram_gb=lambda available: ram,
              torch=SimpleNamespace(utils=SimpleNamespace(data=SimpleNamespace(Dataset=object))),
              _geo_aug=SimpleNamespace(transforms=[resize, random_crop]),
              T=SimpleNamespace(Compose=lambda steps: steps[0], functional=ops, Resize=Resize),
              _to_norm=Mock(side_effect=lambda im, size: im.resize((size, size)).tobytes()))
    exec(dedent(src[src.index("        class _KDPairDataset"):src.index("        _kd_src =")]), ns)
    return ns["_KDPairDataset"]([(path, 7)], train=train), resize, ns["_to_norm"]


@pytest.mark.parametrize("kw,hits", [
    ({}, True), ({"ram": None}, False), ({"ram": 20}, False), ({"width": 19}, False),
    ({"context": None}, False),
])
def test_cache_exact_across_new_crops(cells, tmp_path, kw, hits):
    data, resize, _ = dataset(cells, tmp_path, **kw)
    baseline, _, _ = dataset(cells, tmp_path, width=kw.get("width", 11), context=None)
    rows = [data[0] for _ in range(3)]
    assert rows == [baseline[0] for _ in range(3)]
    assert rows[0] == rows[2] and all(a != b for a, b in zip(rows[0][:2], rows[1][:2]))
    assert resize.calls == (1 if hits else 3)


def test_validation_never_normalises_a_teacher(cells, tmp_path):
    data, _, norm = dataset(cells, tmp_path, train=False)
    assert data[0] == data[0] and norm.call_count == 2
    assert [call.args[1] for call in norm.call_args_list] == [4, 4]


@pytest.mark.skipif("fork" not in multiprocessing.get_all_start_methods(), reason="needs fork")
def test_worker_publishes_to_other_workers(cells, tmp_path):
    data, resize, _ = dataset(cells, tmp_path)
    proc = multiprocessing.get_context("fork").Process(target=data.__getitem__, args=(0,))
    proc.start()
    proc.join(timeout=5)
    assert proc.exitcode == 0
    assert data[0][2] == 7 and resize.calls == 0


def test_loss_logging_still_sums_in_order(cells):
    src = cells[1]
    values = np.array([1e10, .1, -1e10, .3], dtype=np.float32)
    ns = dict(_kd_losses=values, torch=SimpleNamespace(stack=lambda x: SimpleNamespace(cpu=lambda: x)))
    exec(dedent(src[src.index("            run = 0.0"):src.index("            _kd_train_s =")]), ns)
    expected = 0.
    for x in values:
        expected += x.item()
    assert ns["run"] == expected
    assert src.index("loss.backward()") < src.index("_kd_losses.append(loss.detach())")
    assert "with amp_ctx():\n                    with torch.no_grad():\n                        t_feats" in src


@pytest.mark.parametrize("skip", [False, True])
def test_converter_preserves_float32_gate(cells, tmp_path, skip):
    setup, kd, _ = cells
    (tmp_path / "bin").mkdir()
    (tmp_path / "bin/python").touch()
    proc = Mock(return_value=SimpleNamespace(returncode=0))
    ns = dict(Path=Path, os=SimpleNamespace(environ={}, pathsep=":"), AQUA_EXPORT_ENV=tmp_path,
              subprocess=SimpleNamespace(run=proc))
    exec(setup[setup.index("AQUA_SKIP_DYNAMIC_RANGE ="):setup.index("def aqua_verify_tflite")], ns)
    assert ns["AQUA_SKIP_DYNAMIC_RANGE"] is False
    ns["AQUA_SKIP_DYNAMIC_RANGE"] = skip
    (tmp_path / "int8.tflite").touch()
    with pytest.raises(RuntimeError, match="exactly one"):
        ns["aqua_onnx_to_tflite"]("graph", tmp_path)
    chosen = tmp_path / "student_float32.tflite"
    chosen.touch()
    assert ns["aqua_onnx_to_tflite"]("graph", tmp_path) == chosen
    code = proc.call_args.args[0][2]
    compile(code, "<converter>", "exec")
    assert f"output_dynamic_range_quantized_tflite={not skip}," in code
    assert "aqua_verify_tflite(aqua_onnx_to_tflite(" in setup
    assert kd.index("aqua_verify_tflite(") < kd.index("AQUA_EXPORT_SUCCEEDED = True")


def test_only_candidate_sessions_bound_their_pools(cells):
    src = cells[2]
    runtime = Mock()
    ns = dict(ort=runtime)
    exec(src[src.index("def _ort_session"):src.index("def _ort_logits")], ns)
    ns["_ort_session"]("default")
    opts = runtime.SessionOptions.return_value
    opts.add_session_config_entry.assert_not_called()
    assert "intra_op_num_threads" not in vars(opts)
    ns["_ort_session"]("bounded", threads=8)
    assert opts.intra_op_num_threads == 8 and opts.inter_op_num_threads == 1
    opts.add_session_config_entry.assert_called_once_with("session.intra_op.allow_spinning", "0")
    assert runtime.InferenceSession.call_args.kwargs["providers"] == ["CPUExecutionProvider"]


def test_failed_retry_cannot_reuse_aqua_success(cells):
    kd = cells[1]
    start = kd.index("if FAMILY_CONFIG.get('distill'):")
    ns = dict(FAMILY_CONFIG={"distill": True}, AQUA_EXPORT_SUCCEEDED=True)
    exec(kd[start:kd.index("    try:", start)] + "    pass\n", ns)
    assert ns["AQUA_EXPORT_SUCCEEDED"] is False

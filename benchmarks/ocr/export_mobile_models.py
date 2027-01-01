"""Export the exact RapidOCR 3.10.1 weights with on-device CTC reduction."""
import json
from pathlib import Path
import shutil

import numpy as np
import onnx
import onnxruntime as ort
import rapidocr
from onnx import helper, TensorProto

source = Path(rapidocr.__file__).parent / 'models'
output = Path(__file__).resolve().parents[2] / 'mobile/assets/ocr'
output.mkdir(parents=True, exist_ok=True)
shutil.copyfile(source / 'PP-OCRv6_det_small.onnx', output / 'det.onnx')
shutil.copyfile(source / 'ch_ppocr_mobile_v2.0_cls_mobile.onnx', output / 'cls.onnx')
original_path = source / 'PP-OCRv6_rec_small.onnx'
model = onnx.load(original_path)
characters = next(item.value for item in model.metadata_props if item.key == 'character').splitlines()
(output / 'characters.json').write_text(json.dumps([''] + characters + [' '], ensure_ascii=False))
old_output = model.graph.output[0].name
model.graph.node.append(helper.make_node('ArgMax', [old_output], ['ctc_indices'], axis=2, keepdims=0))
model.graph.node.append(helper.make_node('ReduceMax', [old_output], ['ctc_scores'], axes=[2], keepdims=0))
# ReduceMax takes axes as an input in opset 18 and later.
if next(op.version for op in model.opset_import if op.domain == '') >= 18:
    model.graph.node.pop()
    model.graph.initializer.append(helper.make_tensor('ctc_axis', TensorProto.INT64, [1], [2]))
    model.graph.node.append(helper.make_node('ReduceMax', [old_output, 'ctc_axis'], ['ctc_scores'], keepdims=0))
del model.graph.output[:]
model.graph.output.extend([helper.make_tensor_value_info('ctc_indices', TensorProto.INT64, [None, None]), helper.make_tensor_value_info('ctc_scores', TensorProto.FLOAT, [None, None])])
onnx.checker.check_model(model)
onnx.save(model, output / 'rec.onnx')
original = ort.InferenceSession(str(original_path), providers=['CPUExecutionProvider'])
modified = ort.InferenceSession(str(output / 'rec.onnx'), providers=['CPUExecutionProvider'])
x = np.random.default_rng(12).uniform(-1, 1, (1, 3, 48, 320)).astype(np.float32)
logits = original.run(None, {'x': x})[0]
indices, scores = modified.run(None, {'x': x})
np.testing.assert_array_equal(indices, logits.argmax(axis=2))
np.testing.assert_allclose(scores, logits.max(axis=2))
print('CTC reductions match original model; character count:', len(characters) + 2)

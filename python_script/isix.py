"""Local IsiX viewer snapshot. Import this module in a trusted viewer script."""
import json
import math
import os
import runpy
import sys
from array import array
from pathlib import Path


class Image:
    def __init__(self, index, metadata):
        self._index = index
        self.slice = metadata["slice"]
        self.phase = metadata["phase"]
        self.geometry = metadata["geometry"]
        self.width = self.geometry["columns"]
        self.height = self.geometry["rows"]
        self.format = metadata["format"]
        self.dicom = metadata["dicom"]
        self.rois = metadata["rois"]
        self.is_suv = metadata["isSUV"]
        self.acquisition_date = metadata.get("acquisitionDate")
        file = metadata.get("file")
        self.dicom_path = _root / file if file else None

    def pixels(self):
        """Fresh flat row-major array. RGBA channels are interleaved."""
        data = array("f" if self.format == "float32" else "B")
        with (_root / f"{self._index}.pixels").open("rb") as stream:
            data.fromfile(stream, self.width * self.height * (1 if data.typecode == "f" else 4))
        return data

    def numpy(self):
        """Optional dependency. Return an independent, writable (H,W) or (H,W,4) array."""
        import numpy as np
        shape = (self.height, self.width)
        if self.format == "rgba8":
            shape += (4,)
        return np.asarray(self.pixels()).reshape(shape)

    def derive(self, samples):
        """Append a scalar slice to a new viewer. Supply one result per source image."""
        if self.format != "float32" or self._index in _results["derived"]:
            raise ValueError("Expected a scalar source with no previous result")
        values = array("f", _flat(samples, self))
        if len(values) != self.width * self.height or not all(map(math.isfinite, values)):
            raise ValueError("Expected one finite value per source pixel")
        with (_root / f"{self._index}.derived").open("xb") as stream:
            values.tofile(stream)
        _results["derived"].append(self._index)

    def add_roi(self, kind, points, name="Python"):
        """Queue a new outline on this source image. Points are (column, row)."""
        _results["rois"].append(dict(image=self._index, kind=kind, name=name,
                                     points=[[float(x), float(y)] for x, y in points]))

    def add_mask(self, mask, name="Python"):
        """Queue a brush ROI. True or nonzero pixels are inside."""
        values = bytes(255 if x else 0 for x in _flat(mask, self))
        if len(values) != self.width * self.height or not any(values):
            raise ValueError("Expected a nonempty mask matching the source image")
        with (_root / f"{len(_results['rois'])}.mask").open("xb") as stream:
            stream.write(values)
        self.add_roi("brush", [], name)


def _flat(values, image):
    if hasattr(values, "shape") and len(values.shape) > 1:
        if tuple(values.shape) != (image.height, image.width):
            raise ValueError("Expected (height, width)")
        return values.flat
    return values


def _run(root, script):
    global _root, _results, images, current, series
    _root = Path(root)
    snapshot = json.loads((_root / "input.json").read_text(encoding="utf-8"))
    if snapshot["version"] != 1 or sys.byteorder != "little":
        raise ValueError("Unsupported IsiX bridge format")
    _results = {"version": 1, "derived": [], "rois": []}
    series = snapshot["series"]
    images = tuple(Image(i, metadata) for i, metadata in enumerate(snapshot["images"]))
    current = images[snapshot["current"]]
    sys.modules["isix"] = sys.modules[__name__]
    sys.path.insert(0, os.path.dirname(script))
    sys.argv = [script]
    try:
        runpy.run_path(script, run_name="__main__")
    except SystemExit as error:
        if error.code not in (None, 0):
            raise
    (_root / "output.json").write_text(json.dumps(_results, allow_nan=False), encoding="utf-8")


if __name__ == "__main__":
    _run(*sys.argv[1:])

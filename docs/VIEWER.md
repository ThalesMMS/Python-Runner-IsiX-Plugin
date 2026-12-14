# Python scripts for the IsiX viewer

Open a 2D viewer and choose **Plugins › Image Filters › Run Python on Viewer…**.
Select a trusted local Python file and click **Run Script**. You can edit and run
that file again without rebuilding the plugin. Try [viewer_results.py](../examples/viewer_results.py)
on a synthetic study first.

By default only the current image is shared. **All slices of the current phase**
takes the slices in viewer order at that phase. **Include full DICOM files**
also copies matching local files, when available. A multiframe file may include
other images. Leave this off when you only need pixel values or selected attributes.

## Read a snapshot

```python
import isix

image = isix.current
print(image.dicom.get("Modality"), image.width, image.height)
for roi in image.rois:
    print(roi["name"], roi["kind"], roi.get("statistics", {}).get("mean"))
```

- `isix.images` is a tuple. `isix.current` is the image selected at the start of
  the run. `isix.series` contains `sliceCount`, `phaseCount`, `currentSlice` and
  `currentPhase`. Each image has its original zero-based `slice` and `phase`.
- `image.pixels()` reads a fresh flat Python array in row-major order. For
  `image.format == "float32"` it contains viewer values with rescaling already
  applied. Check `image.is_suv` for SUV conversion. For `"rgba8"` each pixel
  uses four interleaved bytes. With NumPy installed, `image.numpy()` returns
  an independent array shaped (rows, columns) or (rows, columns, 4).
- `image.geometry` contains rows, columns, rowSpacing, columnSpacing, position,
  orientation, sliceThickness, sliceInterval and sliceLocation.
  Pixel coordinates are (column, row), with the first center at (0, 0).
- `image.dicom` contains the available DICOM attributes under keyword names,
  including Modality, StudyInstanceUID, SeriesInstanceUID, SOPInstanceUID,
  EchoTime, RepetitionTime, RescaleSlope, RescaleIntercept and geometry.
  `image.acquisition_date` is an ISO 8601 string or None.
- `image.dicom_path` is a temporary Path or None. For additional tags, install
  pydicom in the selected virtual environment and use
  `pydicom.dcmread(image.dicom_path, stop_before_pixels=True)` when present.
  The source file may differ from processed viewer pixels.
- Each ROI dictionary contains id, kind, name, comment, selected, showsTextBox,
  points and patientPoints. Optional statistics include mean, standardDeviation,
  minimum, maximum, sum, area and length when available. The bundled SDK does
  not expose the bitmap of an existing brush ROI.

## Return results

```python
import isix

for image in isix.images:
    if image.format != "float32":
        continue
    values = image.pixels()
    image.derive(max(0, x) for x in values)
    if any(x > 800 for x in values):
        image.add_mask((x > 800 for x in values), "Example threshold")
isix.current.add_roi("point", [(0, 0)], "Origin")
```

- `derive(values)` queues one scalar image per source, in call order, for a
  new in-memory series. Provide finite Float32 values in source dimensions as
  a flat iterable or a 2D NumPy array. The original pixels stay unchanged.
- `add_roi(kind, points, name)` creates a new ROI on the source slice and phase.
  Use point (1), line (2), rectangle or oval (two opposite corners), polygon
  (3 or more), or polyline (2 or more). Keep points inside the image.
- `add_mask(values, name)` takes a nonempty, full-size mask. Nonzero samples
  become a brush ROI. New ROIs follow the viewer's usual persistence rules.
- `print()` returns text to the alert (up to 4,000 characters). The plugin does
  not log the script's stdout or stderr. Run the command again to stop a job.

## Data handling and limits

Scripts execute locally with the user's permissions. Python isolated mode
ignores PYTHONPATH and user site packages but provides **no sandbox**. Use only
trusted scripts, modules and environments. Pixels, UIDs, ROI annotations and
full DICOM files may identify people. The helper uses a private temporary
directory for each run and removes it on return, failure or cancellation. An
abrupt host termination can leave files behind. A script can keep its own copies.

The helper writes a versioned JSON manifest after successful script completion.
Pixels, derived images and masks use separate little-endian binary files. The
plugin checks source versions, result dimensions and ROI geometry before applying
changes. It discards failed runs and attempts to remove newly added ROIs if the
host rejects a later operation. Results are limited to 1 GiB total, including
an 8 MiB maximum manifest and up to 4,096 ROIs. Large phases require local
temporary storage and enough RAM to open the derived series.

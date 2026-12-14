"""Choose this with Run Python on Viewer. Uses only the Python standard library."""
import isix

for image in isix.images:
    print("Slice", image.slice, image.dicom.get("Modality"), image.width, "×", image.height)
    for roi in image.rois:
        print(roi["name"], roi["kind"], roi.get("statistics"))
    if image.format == "float32":
        # Example transform only. Keep the original image unchanged.
        pixels = image.pixels()
        image.derive(max(0, value) for value in pixels)
isix.current.add_roi("point", [[(isix.current.width - 1) / 2, (isix.current.height - 1) / 2]],
                     "Python · center")

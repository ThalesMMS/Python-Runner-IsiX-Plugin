# Example scripts

Choose **Run Python on Viewer…** with [viewer_results.py](../examples/viewer_results.py) to
read ROIs, add a center point and open a derived series with negative values clipped to zero.
See the [viewer API](VIEWER.md). The other examples below run from Terminal.

| Script | Does | Needs |
| --- | --- | --- |
| `basic_dicom_info.py <file.dcm>` | prints patient, study, series and image attributes of one DICOM file | `pydicom` |
| `batch_processing.py <folder>` | walks a folder, reads every DICOM file, reports progress and a summary by study, counting files it could not read | `pydicom` |
| `custom_filter.py <file.dcm> [gaussian_sigma] [edge_sigma]` | applies Gaussian smoothing, Sobel edges and contrast stretching to the pixel data and prints statistics of each result | `pydicom`, `numpy`, `scipy` |

```bash
python3 -m venv ~/venvs/pythonrunner
~/venvs/pythonrunner/bin/python3 -m pip install pydicom numpy scipy
~/venvs/pythonrunner/bin/python3 examples/basic_dicom_info.py /path/to/image.dcm
```

## Using a command-line example from the plugin

1. Copy the example's functions into `python_script/main.py` and call them from
   `main()` with absolute paths (the script gets no arguments and its working
   directory is the application's).
2. List its packages in `python_script/requirements.txt`.
3. Rebuild and reinstall the plugin, then in **Plugins › Others › Python Runner
   Preferences…** select or create a venv, turn on *Auto-activate* and choose
   **Install Packages › Install Bundled Requirements**.
4. **Run Python Script**: the alert shows what the script printed.

Print results to stdout (they become the alert's text) and errors to stderr,
and exit with a non-zero status on failure: the alert then shows both streams
and the status. Keep output short; the alert shows up to 4,000 characters.

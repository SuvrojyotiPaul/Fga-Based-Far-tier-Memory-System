import ctypes
import sys
from pathlib import Path

PROJECT_DIR = Path(__file__).resolve().parent
BITFILE = PROJECT_DIR / "ramtest.bit"
API_DIR = PROJECT_DIR / "FrontPanel-Ubuntu24.04LTS-x64-5.3.6" / "API"
PY_API_DIR = API_DIR / "Python"
LIB_PATH = API_DIR / "libokFrontPanel.so.5.3.6"

if not BITFILE.is_file():
    raise SystemExit(f"ERROR: Bitfile not found: {BITFILE}")
if not PY_API_DIR.is_dir():
    raise SystemExit(f"ERROR: FrontPanel Python folder not found: {PY_API_DIR}")
if not LIB_PATH.is_file():
    raise SystemExit(f"ERROR: FrontPanel library not found: {LIB_PATH}")

sys.path.insert(0, str(PY_API_DIR))
ctypes.CDLL(str(LIB_PATH), mode=ctypes.RTLD_GLOBAL)
import ok

dev = ok.okCFrontPanel()

err = dev.OpenBySerial("")
if err != ok.okCFrontPanel.NoError:
    raise SystemExit(f"ERROR: OpenBySerial failed: {err} | {dev.GetLastErrorMessage()}")

err = dev.ConfigureFPGA(str(BITFILE))
if err != ok.okCFrontPanel.NoError:
    raise SystemExit(f"ERROR: ConfigureFPGA failed: {err} | {dev.GetLastErrorMessage()}")

if dev.IsFrontPanelEnabled():
    print(f"FPGA configured OK: {BITFILE}")
else:
    print("FPGA configured, but FrontPanel host interface was not detected.")

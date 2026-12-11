"""Vstupní bod pro zabalený program (PyInstaller) i `python run_cad3d.py`."""
import sys
if len(sys.argv) > 1 and sys.argv[1] == "--cli":
    from cad3d.api import cli
    sys.exit(cli(sys.argv[2:]))
from cad3d.app import main
sys.exit(main())

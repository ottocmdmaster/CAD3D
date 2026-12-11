import sys
if len(sys.argv) > 1 and sys.argv[1] == "--cli":
    from .api import cli
    sys.exit(cli(sys.argv[2:]))
from .app import main
sys.exit(main())

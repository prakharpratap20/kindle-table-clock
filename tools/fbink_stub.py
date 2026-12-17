#!/usr/bin/env python3
import sys, json, os
with open(os.environ["FBLOG"], "a") as f: f.write(json.dumps(sys.argv[1:]) + "\n")

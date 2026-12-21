import ast
import subprocess
import sys

# Check if files parse correctly
files_to_check = [
    'lib/main.dart',
    'lib/cloud_media.dart',
    'lib/auto_gps_discovery.dart',
    'lib/teacher_screen.dart',
    'lib/teacher_module.dart',
    'lib/global_radar.dart',
]

# Dart files are not Python, so this won't work. Let me just check flutter analyze.
result = subprocess.run(
    ['flutter', 'analyze'],
    capture_output=True,
    text=True,
    timeout=600,
)
print("STDOUT:")
print(result.stdout)
print("STDERR:")
print(result.stderr)
print("Return code:", result.returncode)

import subprocess
result = subprocess.run(
    ['flutter', 'analyze'],
    capture_output=True,
    text=True,
    cwd=r'C:\Users\Hemta\Desktop\Family-R',
    timeout=600,
)
print('STDOUT:')
print(result.stdout)
print('STDERR:')
print(result.stderr)
print('Return code:', result.returncode)

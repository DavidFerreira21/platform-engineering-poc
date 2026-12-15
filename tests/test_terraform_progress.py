from pathlib import Path
import select
import subprocess
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / "workflow-plane/argo-workflows/iacstack/progress.py"


class ProgressTest(unittest.TestCase):
    def test_live_progress(self):
        with subprocess.Popen(["python3", SCRIPT], stdin=subprocess.PIPE,
                              stdout=subprocess.PIPE, text=True) as process:
            process.stdin.write('module.eks["private"].aws_eks_cluster.this[0]: Still creating... [10m20s elapsed]\n')
            process.stdin.flush()
            self.assertTrue(select.select([process.stdout], [], [], 5)[0])
            self.assertEqual(process.stdout.readline(), 'module.eks[?].aws_eks_cluster.this[0]: Still creating... [10m20s elapsed]\n')
            self.assertIsNone(process.poll())
            output, _ = process.communicate(
                'aws_vpc.main: Refreshing state... [id=hidden]\n'
                'aws_vpc.main: Creation complete after 4s [id=hidden]\n'
                'aws_vpc.main: Still modifying... [id=hidden, 10s elapsed]\n'
                'Apply complete! Resources: 1 added, 0 changed, 0 destroyed.\n'
                'Outputs:\npassword = "hidden"\n'
                'Error: failed using hidden\n  with aws_vpc.main,\n'
                'InvalidParameterException: hidden `iam:GetRole`\n')
        self.assertNotIn("hidden", output)
        for part in ("Refreshing state...", "Creation complete after 4s", "10s elapsed",
                     "Apply complete!", "Error:", "with aws_vpc.main", "iam:GetRole"):
            self.assertIn(part, output)

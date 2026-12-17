import csv
import subprocess
import tempfile
import sys
import unittest
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"scripts"))
from results import summarize


class Results(unittest.TestCase):
    def test_mesh_repeat(self):
        rows = [dict(mode="m",full=0,frame=i,seq=i,crc_seq=i-1,crc=0x10aa6114,
                     swaps=i,us=i*16667,elapsed_us=15000,tiles=256,skipped=944,
                     bytes=131072,triangles=8,input_bytes=213,underflows=0,
                     memory_error=0,errors=0,cycles=3,delay=20,reads=i,
                     vblanks=i,min_fifo=20,peak=35) for i in range(132)]
        rows[0]["crc"]=0  # Image from before the command trace
        self.assertFalse(summarize(rows)[1])
        rows[130]["crc"]^=1
        self.assertIn("mesh repeat mismatch at 130",summarize(rows)[1])

    def test_rollover_and_faults(self):
        rows = [dict(mode="q",full=0,frame=i,seq=i,crc_seq=i-1,crc=0xc242ba6e,
                     swaps=(i-2)%2**32,us=(i*20000-50000)%2**32,elapsed_us=19000,
                     tiles=300,skipped=900,bytes=153600,triangles=2,input_bytes=63,
                     underflows=0,memory_error=0,errors=0,cycles=3,delay=20,reads=i,
                     vblanks=i,min_fifo=20,peak=35) for i in range(6)]
        result, errors = summarize(rows)
        self.assertFalse(errors)
        self.assertEqual(result["fps"],50)
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp)/"run.csv"
            with path.open("w", newline="") as f:
                writer = csv.DictWriter(f,fieldnames=list(rows[0]))
                writer.writeheader()
                writer.writerows(rows)
            cli = Path(__file__).resolve().parents[1]/"scripts"/"results.py"
            run = subprocess.run([sys.executable,"-B",str(cli),str(path)],
                                 capture_output=True,text=True)
            self.assertEqual(run.returncode,0,run.stderr)
            self.assertIn("mode q",run.stdout)
            self.assertIn("fps 50",run.stdout)
        rows[3]["crc"]=0
        rows[-1]["underflows"]=1
        self.assertEqual(len(summarize(rows)[1]),2)
        with self.assertRaises(ValueError):
            summarize(rows[:2]+rows[3:])


if __name__=="__main__":
    unittest.main()

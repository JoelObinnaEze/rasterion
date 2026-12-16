import sys
import unittest
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"scripts"))
from results import summarize


class Results(unittest.TestCase):
    def test_rollover_and_faults(self):
        rows = [dict(mode="q",full=0,frame=i,seq=i,crc_seq=i-1,crc=0xc242ba6e,
                     swaps=(i-2)%2**32,us=(i*20000-50000)%2**32,elapsed_us=19000,
                     tiles=300,skipped=900,bytes=153600,triangles=2,input_bytes=63,
                     underflows=0,memory_error=0,errors=0,cycles=3,delay=20,reads=i,
                     vblanks=i,min_fifo=20,peak=35) for i in range(6)]
        result, errors = summarize(rows)
        self.assertFalse(errors)
        self.assertEqual(result["fps"],50)
        rows[3]["crc"]=0
        rows[-1]["underflows"]=1
        self.assertEqual(len(summarize(rows)[1]),2)
        with self.assertRaises(ValueError):
            summarize(rows[:2]+rows[3:])


if __name__=="__main__":
    unittest.main()

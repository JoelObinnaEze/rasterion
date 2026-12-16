import unittest
from reference import render

class Coverage(unittest.TestCase):
    def test_diagonal(self):
        a, b, c, d = [(x, y, 65535) for x, y in [(0,0),(32,0),(32,32),(0,32)]]
        upper, lower = (a,b,c,1), (a,d,c,2)
        for order in ([upper, lower], [lower, upper]):
            self.assertEqual(render(order, 3, 2, 2), [1,1,2,1])
        self.assertEqual(render([lower, (a,d,c,4)], 3, 2, 2), [3,3,2,3])

if __name__ == '__main__':
    unittest.main()

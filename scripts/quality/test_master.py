import csv
import unittest
from pathlib import Path
from master import validate


class MasterTests(unittest.TestCase):
    def setUp(self):
        path = Path(__file__).resolve()
        with (path.parents[2] / 'LocalGovernmentCodeJapan_Knowledge.csv').open(encoding='utf-8-sig', newline='') as f:
            self.rows = list(csv.reader(f))
        self.codes = set(path.with_name('codes.txt').read_text().splitlines())

    def test_missing(self):
        self.assertTrue(validate(self.rows[:-1], self.codes))

    def test_replaced(self):
        self.rows[-1][0] = '47999'
        self.assertTrue(validate(self.rows, self.codes))

    def test_duplicate(self):
        self.assertTrue(validate(self.rows + [self.rows[-1]], self.codes))

    def test_column_order(self):
        for row in self.rows:
            row[7], row[8] = row[8], row[7]
        self.assertTrue(validate(self.rows, self.codes))

    def test_invalid_spots(self):
        self.rows[2][-1] = '[{}]'
        self.assertTrue(validate(self.rows, self.codes))

    def test_wrong_prefecture(self):
        self.rows[2][6] = '02'
        self.assertTrue(validate(self.rows, self.codes))

import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

SCRIPT = Path(__file__).with_name('cobertura_por_capa.py')


class CoverageTests(unittest.TestCase):
    def run_report(self, domain_hits=8, domain_total=10, extra='', empty=False):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        root = Path(directory.name)
        report = root / 'lcov.info'
        records = []
        for path, covered, total in [
            ('lib/features/reservas/models/reserva.dart', domain_hits, domain_total),
            ('lib/features/reservas/services/paypal_service.dart', 1, 2),
            ('lib/features/reservas/views/paypal_webview.dart', 1, 4),
        ]:
            records.append(f'SF:{path}\n' + '\n'.join(
                f'DA:{i+1},{int(i < covered)}' for i in range(total)) + '\nend_of_record\n')
        report.write_text('' if empty else ''.join(records) + extra, encoding='utf-8')
        config = root / 'umbrales.json'
        config.write_text(json.dumps({'dominio': 80, 'datos': 50, 'presentacion': 25}))
        result = subprocess.run([sys.executable, '-X', 'utf8', str(SCRIPT), str(report), '--thresholds',
                                 str(config), '--output', str(root / 'out')],
                                capture_output=True, text=True, encoding='utf-8')
        return result, root

    def test_exact_threshold_and_layer_counts(self):
        result, _ = self.run_report()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('| dominio | 8 | 10 | 80.00% | 80% |', result.stdout)
        self.assertIn('| datos | 1 | 2 | 50.00% | 50% |', result.stdout)
        self.assertIn('| presentacion | 1 | 4 | 25.00% | 25% |', result.stdout)

    def test_deleted_tests_block_pipeline(self):
        result, root = self.run_report(domain_hits=7)
        self.assertEqual(result.returncode, 1)
        self.assertIn('dominio: 70.00% < umbral 80%', result.stdout)
        self.assertTrue((root / 'out/resumen.md').exists())

    def test_generated_files_do_not_count_and_duplicates_merge(self):
        result, root = self.run_report(extra=(
            'SF:lib/entity.g.dart\nDA:1,0\nend_of_record\n'
            'SF:lib/features/reservas/models/reserva.dart\nDA:10,1\nend_of_record\n'))
        self.assertEqual(result.returncode, 0)
        self.assertIn('| dominio | 9 | 10 | 90.00%', result.stdout)
        self.assertNotIn('entity.g.dart', (root / 'out/filtrado.info').read_text())

    def test_empty_report_fails(self):
        result, _ = self.run_report(empty=True)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('vacío', result.stderr)

    def test_empty_domain_fails(self):
        result, _ = self.run_report(domain_total=0, domain_hits=0)
        self.assertEqual(result.returncode, 1)
        self.assertIn('dominio: sin líneas medibles', result.stdout)


if __name__ == '__main__':
    unittest.main()

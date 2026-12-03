"""Reporte LCOV de GameOn. Sin dependencias externas; falla ante capas vacías."""
import argparse
import fnmatch
import json
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
GENERATED = ('*.g.dart', '*.freezed.dart', '*.gr.dart', 'firebase_options.dart',
             '*generated_plugin_registrant.dart')


def layer(path):
    if '/models/' in path or path.endswith('/auth_form_validators.dart'):
        return 'dominio'
    if '/services/' in path or '/config/' in path:
        return 'datos'
    return 'presentacion'  # MVVM: views, widgets, viewmodels, theme y main.


def read_lcov(report):
    files = {}
    current = None
    for line in report.read_text(encoding='utf-8').splitlines():
        if line.startswith('SF:'):
            path = line[3:].replace('\\', '/')
            if '/lib/' in path:
                path = 'lib/' + path.split('/lib/', 1)[1]
            if not path.startswith('lib/'):
                raise ValueError(f'Ruta LCOV fuera de lib: {path}')
            current = None if any(fnmatch.fnmatch(path.split('/')[-1], g)
                                  for g in GENERATED) else path
            if current:
                files.setdefault(current, {})
        elif line.startswith('DA:') and current:
            number, hits, *_ = line[3:].split(',')
            lines = files[current]
            lines[int(number)] = lines.get(int(number), 0) + int(hits)
    if not files:
        raise ValueError('Reporte LCOV vacío o sin fuentes de la aplicación')
    return files


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('lcov', type=Path)
    parser.add_argument('--record-baseline', action='store_true',
                        help='Guardar pisos medidos de datos y presentación (solo preparación)')
    parser.add_argument('--report-only', action='store_true')
    parser.add_argument('--title', default='Cobertura actual de GameOn')
    parser.add_argument('--thresholds', type=Path, default=ROOT / 'scripts/umbrales_cobertura.json')
    parser.add_argument('--output', type=Path, default=ROOT / 'gameon_mobile/coverage')
    args = parser.parse_args()
    files = read_lcov(args.lcov)
    stats = {name: [0, 0] for name in ('dominio', 'datos', 'presentacion')}
    for path, lines in files.items():
        stats[layer(path)][0] += sum(hits > 0 for hits in lines.values())
        stats[layer(path)][1] += len(lines)
    config = args.thresholds
    if args.record_baseline:
        if any(total == 0 for _, total in stats.values()):
            raise ValueError('No se puede fijar una línea base con capas vacías')
        domain_threshold = json.loads(config.read_text(encoding='utf-8'))['dominio']
        config.write_text(json.dumps({name: domain_threshold if name == 'dominio' else
                          covered * 100 // total for name, (covered, total) in stats.items()},
                          indent=2) + '\n', encoding='utf-8')
    thresholds = json.loads(config.read_text(encoding='utf-8'))
    rows = ['<!-- gameon-coverage -->', f'## {args.title}', '',
            '| Capa | Líneas cubiertas | Líneas totales | Porcentaje | Umbral |',
            '|---|---:|---:|---:|---:|']
    failures = []
    for name, (covered, total) in stats.items():
        percentage = covered * 100 / total if total else 0
        rows.append(f'| {name} | {covered} | {total} | {percentage:.2f}% | {thresholds[name]}% |')
        if not total or covered * 100 < thresholds[name] * total:
            failures.append(f'{name}: {percentage:.2f}% < umbral {thresholds[name]}%'
                            if total else f'{name}: sin líneas medibles')
    covered = sum(s[0] for s in stats.values())
    total = sum(s[1] for s in stats.values())
    if not total:
        raise ValueError('Reporte LCOV sin líneas medibles')
    rows.extend(['', f'Cobertura global: **{covered * 100 / total:.2f}%** ({covered}/{total}).',
                 '', 'Resultado: ' + ('RECHAZADO' if failures else 'APROBADO')])
    rows.extend(f'- {failure}' for failure in failures)
    args.output.mkdir(parents=True, exist_ok=True)
    markdown = '\n'.join(rows) + '\n'
    (args.output / 'resumen.md').write_text(markdown, encoding='utf-8')
    # El HTML y el resumen usan exactamente el mismo LCOV filtrado.
    filtered = []
    for path, lines in sorted(files.items()):
        filtered.extend([f'SF:{path}', *(f'DA:{n},{h}' for n, h in sorted(lines.items())),
                         f'LF:{len(lines)}', f'LH:{sum(h > 0 for h in lines.values())}',
                         'end_of_record'])
    (args.output / 'filtrado.info').write_text('\n'.join(filtered) + '\n', encoding='utf-8')
    print(markdown)
    return 1 if failures and not args.report_only else 0


if __name__ == '__main__':
    try:
        sys.exit(main())
    except (OSError, ValueError, KeyError) as error:
        sys.exit(f'Error de cobertura: {error}')

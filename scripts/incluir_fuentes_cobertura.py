"""Incluye todas las bibliotecas para medir también código nunca importado por las pruebas."""
import fnmatch
from pathlib import Path
import sys

app = Path(sys.argv[1] if len(sys.argv) > 1 else 'gameon_mobile')
generated = ('*.g.dart', '*.freezed.dart', '*.gr.dart', 'firebase_options.dart',
             '*generated_plugin_registrant.dart')
imports = []
for source in sorted((app / 'lib').rglob('*.dart')):
    if not any(fnmatch.fnmatch(source.name, pattern) for pattern in generated):
        relative = source.relative_to(app / 'lib').as_posix()
        imports.append(f"import 'package:gameon/{relative}';")
target = app / 'test/coverage_inventory.dart'
target.write_text('// Archivo temporal de instrumentación; no omite pruebas.\n'
                  + '\n'.join(imports) + '\n', encoding='utf-8')
test = app / 'test/features/perfil/auth_form_validators_test.dart'
directive = "import '../../coverage_inventory.dart';\n"
content = test.read_text(encoding='utf-8')
if directive not in content:
    test.write_text(directive + content, encoding='utf-8')
print(f'Inventario: {len(imports)} bibliotecas de GameOn')

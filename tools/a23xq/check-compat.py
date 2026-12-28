#!/usr/bin/env python3
"""Compare A23 5.4 FCM-5 config requirements and vendor import CRCs offline."""
import argparse
from pathlib import Path
import subprocess
import xml.etree.ElementTree as ET


def options(path):
    config = {}
    for line in path.read_text().splitlines():
        if line.startswith('CONFIG_') and '=' in line:
            key, value = line.split('=', 1)
            config[key] = value.strip('"')
    return config


def misses(config, requirements):
    for item in requirements:
        key = item.findtext('key')
        value = item.find('value')
        if not key or value is None or value.get('type') not in ('tristate', 'string'):
            raise ValueError('Unrecognized kernel requirement')
        actual = config.get(key, 'n')
        if actual != value.text:
            yield f'{key} expected {value.text}, got {actual}'


def matrix_errors(config, path):
    groups = ET.parse(path).findall('kernel')
    applicable = 0
    for group in groups:
        if not group.get('version', '').startswith('5.4.') or group.get('level') != '5':
            continue
        if int(group.get('version').split('.')[2]) > 254:
            raise ValueError('Matrix requires a newer patch level')
        if any(misses(config, group.findall('conditions/config'))):
            continue
        applicable += 1
        yield from misses(config, group.findall('config'))
    if not applicable:
        raise ValueError('No 5.4 FCM-5 requirements matched')


def check_modules(symvers, directory):
    exports = {}
    for line in symvers.read_text().splitlines():
        crc, name, *_ = line.split()
        exports[name] = int(crc, 16)
    modules = sorted(directory.glob('*.ko'))
    if not modules or not exports.get('module_layout'):
        raise ValueError('Need a populated module directory and versioned Module.symvers')
    failed = 0
    for module in modules:
        output = subprocess.check_output(
            ['modprobe', '--show-modversions', str(module.resolve())], text=True)
        imports = {name: int(crc, 16) for crc, name in
                   (row.split() for row in output.splitlines())}
        if 'module_layout' not in imports:
            raise ValueError(f'{module.name} lacks a versioned module_layout')
        unknown = imports.keys() - exports.keys()
        bad = {key for key in imports.keys() & exports.keys() if imports[key] != exports[key]}
        if unknown or bad:
            failed += 1
            print(f'{module.name}  {len(bad)} mismatches  {len(unknown)} unresolved')
            if 'module_layout' in bad:
                print(f"  module_layout  vendor {imports['module_layout']:#010x}  build {exports['module_layout']:#010x}")
    print(f'{failed} of {len(modules)} modules require investigation')
    return failed


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('config', type=Path)
    parser.add_argument('matrix', type=Path)
    parser.add_argument('--symvers', type=Path)
    parser.add_argument('--modules', type=Path)
    args = parser.parse_args()
    if bool(args.symvers) != bool(args.modules):
        parser.error('Supply --symvers and --modules together')
    errors = list(matrix_errors(options(args.config), args.matrix))
    for problem in errors:
        print(problem)
    print(f'{len(errors)} FCM-5 config differences')
    failed = check_modules(args.symvers, args.modules) if args.symvers else 0
    return int(bool(errors or failed))


if __name__ == '__main__':
    raise SystemExit(main())

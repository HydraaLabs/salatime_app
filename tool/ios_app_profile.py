#!/usr/bin/env python3
"""Fetch the app's App Store profile from Apple, with iCloud storage enabled.

Adds the iCloud capability to the App ID and creates a profile only where they
are missing; a later run finds them and changes nothing. Nothing is deleted.
The profile is written to a private file, never to the log.
"""
from __future__ import annotations

import argparse
import base64
import hashlib
import os
from pathlib import Path
import plistlib
import subprocess

from ios_release import APP_ID, ICLOUD_STORE
from ios_store_submission import (Client, ReleaseError, TokenSigner, query, relation,
                                  related_id, require, resource)

PROFILE_NAME = 'SalaTime App Store iCloud'
ICLOUD = {'capabilityType': 'ICLOUD', 'settings': [
    {'key': 'ICLOUD_VERSION', 'options': [{'key': 'XCODE_6', 'enabled': True}]}]}


def decode_profile(content):
    result = subprocess.run(['openssl', 'smime', '-inform', 'der', '-verify', '-noverify'],
                            input=content, capture_output=True)
    require(result.returncode == 0, 'Provisioning profile cannot be read')
    return plistlib.loads(result.stdout)


def fingerprints(profile):
    return {hashlib.sha1(cert).hexdigest() for cert in profile.get('DeveloperCertificates', [])}


def app_profile(api, wanted, decode=decode_profile):
    """Return the app profile signed for one of the `wanted` certificates."""
    bundles = [row for row in api.rows(query('/v1/bundleIds', **{'filter[identifier]': APP_ID, 'limit': 200}))
               if row['attributes'].get('identifier') == APP_ID]
    require(len(bundles) == 1, 'Expected exactly one App ID for the app')
    bundle = bundles[0]['id']
    capabilities = {row['attributes'].get('capabilityType')
                    for row in api.rows(f'/v1/bundleIds/{bundle}/bundleIdCapabilities')}
    if 'ICLOUD' not in capabilities:
        api.request('POST', '/v1/bundleIdCapabilities', resource(
            'bundleIdCapabilities', attributes=ICLOUD,
            relationships={'bundleId': relation('bundleIds', bundle)}))
        print('iCloud enabled on the App ID.')
    names = set()
    for row in api.rows(query('/v1/profiles', **{'filter[profileType]': 'IOS_APP_STORE',
                                                'include': 'bundleId', 'limit': 200})):
        attributes = row['attributes']
        names.add(attributes.get('name'))
        if related_id(row, 'bundleId') != bundle or attributes.get('profileState') != 'ACTIVE':
            continue
        content = base64.b64decode(attributes['profileContent'])
        profile = decode(content)
        if profile['Entitlements'].get(ICLOUD_STORE) and fingerprints(profile) & wanted:
            print('Existing App Store profile with iCloud found.')
            return content
    certificates = [row['id'] for row in api.rows('/v1/certificates?limit=200')
                    if row['attributes'].get('certificateContent') and hashlib.sha1(
                        base64.b64decode(row['attributes']['certificateContent'])).hexdigest() in wanted]
    require(len(certificates) == 1, 'The release certificate was not found once in the Apple account')
    number, name = 1, PROFILE_NAME
    while name in names:
        number += 1
        name = f'{PROFILE_NAME} {number}'
    created = api.request('POST', '/v1/profiles', resource(
        'profiles', attributes={'name': name, 'profileType': 'IOS_APP_STORE'},
        relationships={'bundleId': relation('bundleIds', bundle),
                       'certificates': {'data': [{'type': 'certificates', 'id': certificates[0]}]}}))
    content = base64.b64decode(created['data']['attributes']['profileContent'])
    require(bool(decode(content)['Entitlements'].get(ICLOUD_STORE)), 'The new profile has no iCloud storage')
    print(f'App Store profile created: {name}.')
    return content


def self_test():
    certificate = b'certificate'
    wanted = {hashlib.sha1(certificate).hexdigest()}

    def profile(icloud=True, cert=certificate):
        return base64.b64encode(plistlib.dumps({
            'DeveloperCertificates': [cert],
            'Entitlements': {ICLOUD_STORE: 'TEAM.*'} if icloud else {}})).decode()

    class Apple:
        def __init__(self, capabilities, profiles, cert=certificate):
            self.capabilities, self.profiles, self.cert, self.posts = capabilities, profiles, cert, []

        def rows(self, path):
            if 'bundleIdCapabilities' in path:
                return [{'attributes': {'capabilityType': c}} for c in self.capabilities]
            if path.startswith('/v1/bundleIds'):
                return [{'id': 'widget', 'attributes': {'identifier': APP_ID + '.SalaTimeWidget'}},
                        {'id': 'app', 'attributes': {'identifier': APP_ID}}]
            if path.startswith('/v1/certificates'):
                return [{'id': 'cert', 'attributes': {'certificateContent': base64.b64encode(self.cert).decode()}}]
            return self.profiles

        def request(self, method, path, payload):
            self.posts.append((path, payload['data']))
            return {'data': {'attributes': {'profileContent': profile()}}}

    def row(content, state='ACTIVE', bundle='app', name=PROFILE_NAME):
        return {'attributes': {'name': name, 'profileState': state, 'profileContent': content},
                'relationships': {'bundleId': {'data': {'id': bundle}}}}

    ready = Apple(['ICLOUD'], [row(profile())])
    app_profile(ready, wanted, plistlib.loads)
    require(not ready.posts, 'Self-test: a ready account must not change')
    unusable = [row(profile(icloud=False)), row(profile(), state='INVALID'),
                row(profile(), bundle='widget'), row(profile(cert=b'other'))]
    fresh = Apple(['APP_GROUPS'], unusable)
    app_profile(fresh, wanted, plistlib.loads)
    require([path for path, _ in fresh.posts] == ['/v1/bundleIdCapabilities', '/v1/profiles'],
            'Self-test: iCloud must be enabled before the profile is created')
    require(fresh.posts[1][1]['attributes']['name'] == PROFILE_NAME + ' 2', 'Self-test: profile name reused')
    try:
        app_profile(Apple(['ICLOUD'], [], cert=b'other'), wanted, plistlib.loads)
    except ReleaseError:
        pass
    else:
        raise AssertionError('A profile was created for another certificate')
    print('App profile checks passed.')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--self-test', action='store_true')
    parser.add_argument('--output', type=Path)
    args = parser.parse_args()
    if args.self_test:
        self_test()
        return
    require(args.output is not None, '--output is required')
    os.umask(0o077)
    signer = TokenSigner(os.environ['ASC_API_KEY_P8'].encode(), os.environ['ASC_KEY_ID'], os.environ['ASC_ISSUER_ID'])
    try:
        # Both targets are signed with the certificate of the widget's profile.
        widget = decode_profile(base64.b64decode(os.environ['IOS_WIDGET_PROFILE_BASE64'], validate=True))
        content = app_profile(Client(signer), fingerprints(widget))
        args.output.write_text(base64.b64encode(content).decode())
    except ReleaseError as error:
        raise SystemExit(f'App profile: {error}') from None
    finally:
        signer.close()


if __name__ == '__main__':
    main()

"""Reads the photos and videos of an Instagram post.

gallery-dl's Instagram reader needs a signed-in account, so a post shared to
the app would find nothing. yt-dlp's own Instagram reader works without one,
but it stops at "There is no video in this post" for a post of photos. This
runs that reader, keeps the post it loaded, and prints its files the way
gallery-dl's --dump-json does, so the app reads both the same way.

    post-reader.py info URL             files as [[3, url, metadata], ...]
    post-reader.py save URL INDEX DIR   saves file INDEX (from 1) into DIR
"""

import json
import os
import sys
import time
import urllib.parse

from yt_dlp import YoutubeDL
from yt_dlp.extractor.instagram import InstagramIE
from yt_dlp.networking import Request
from yt_dlp.utils import ExtractorError


class _Found(BaseException):
    def __init__(self, product):
        super().__init__()
        self.product = product


class _PostIE(InstagramIE):
    """yt-dlp's reader, stopped at the post it loaded, before it asks for a video."""

    def _extract_product(self, product_info, video_id=None, get_comments=True):
        if isinstance(product_info, list):
            product_info = product_info[0] if product_info else {}
        raise _Found(product_info)


def _best(candidates):
    best = None
    for c in candidates or []:
        if isinstance(c, dict) and isinstance(c.get('url'), str):
            if best is None or (c.get('width') or 0) > (best.get('width') or 0):
                best = c
    return best


def _files(product):
    """(url, metadata) for each photo or video of the post, in its order."""
    user = product.get('user') if isinstance(product.get('user'), dict) else {}
    caption = product.get('caption') if isinstance(product.get('caption'), dict) else {}
    items = [m for m in product.get('carousel_media') or [] if isinstance(m, dict)] or [product]
    files = []
    for item in items:
        video = _best(item.get('video_versions'))
        images = item.get('image_versions2') if isinstance(item.get('image_versions2'), dict) else {}
        pick = video or _best(images.get('candidates'))
        if not pick:
            continue
        if video:
            ext = 'mp4'
        else:
            ext = os.path.splitext(urllib.parse.urlparse(pick['url']).path)[1].lstrip('.').lower() or 'jpg'
        files.append((pick['url'], {
            'category': 'instagram',
            'extension': ext,
            'num': len(files) + 1,
            'username': user.get('username'),
            'fullname': user.get('full_name'),
            'description': caption.get('text'),
            'width': pick.get('width'),
            'height': pick.get('height'),
        }))
    return files


def _read(url, cache):
    ydl = YoutubeDL({'quiet': True, 'no_warnings': True, 'noprogress': True, 'cachedir': cache or False})
    try:
        _PostIE(ydl).extract(url)
    except _Found as found:
        return ydl, _files(found.product)
    return ydl, []


# A post's files, kept for a few minutes: saving each photo of a post must not
# ask Instagram for the post again, which soon trips its limit on visits
# without an account. Its file links stay valid for hours.
_KEEP_S = 15 * 60


def _shortcode(url):
    parts = [p for p in urllib.parse.urlparse(url).path.split('/') if p]
    for i, part in enumerate(parts[:-1]):
        if part in ('p', 'reel', 'reels', 'tv'):
            return parts[i + 1]
    return parts[-1] if parts else 'post'


def _kept_path(url, cache):
    return os.path.join(cache, f'post-{_shortcode(url)}.json') if cache else None


def _load_kept(url, cache):
    path = _kept_path(url, cache)
    try:
        if path and time.time() - os.path.getmtime(path) < _KEEP_S:
            with open(path, encoding='utf-8') as f:
                return [(u, meta) for u, meta in json.load(f)]
    except (OSError, ValueError, TypeError):
        pass
    return None


def _keep(url, cache, files):
    path = _kept_path(url, cache)
    if not path or not files:
        return
    try:
        os.makedirs(cache, exist_ok=True)
        # Lists past their time are never read again.
        now = time.time()
        for name in os.listdir(cache):
            old = os.path.join(cache, name)
            try:
                if name.startswith('post-') and now - os.path.getmtime(old) > _KEEP_S:
                    os.remove(old)
            except OSError:
                pass  # Another item of the same post, saving at the same time, got there first.
        # Items of one post save side by side: each writes its own temporary file.
        tmp = f'{path}.{os.getpid()}.tmp'
        with open(tmp, 'w', encoding='utf-8') as f:
            json.dump(files, f)
        os.replace(tmp, path)
    except OSError:
        pass


def _fail(message):
    message = str(message).strip() or 'nothing found in this post'
    print(message if message.startswith('ERROR') else f'ERROR: {message}', file=sys.stderr)
    sys.exit(1)


def main(argv):
    if len(argv) < 2 or argv[0] not in ('info', 'save'):
        _fail('usage: post-reader.py info URL | save URL INDEX DIR')
    url = argv[1]
    cache = os.environ.get('BOLT_CACHE')
    kept = _load_kept(url, cache) if argv[0] == 'save' else None
    if kept:
        ydl, files = YoutubeDL({'quiet': True, 'no_warnings': True}), kept
    else:
        try:
            ydl, files = _read(url, cache)
        except ExtractorError as e:
            _fail(e.orig_msg if hasattr(e, 'orig_msg') else e)
        if not files:
            _fail('[Instagram] There is no photo or video in this post')
        _keep(url, cache, files)

    if argv[0] == 'info':
        print(json.dumps([[3, u, meta] for u, meta in files]))
        return

    index, folder = int(argv[2]), argv[3]
    if not 1 <= index <= len(files):
        _fail(f'[Instagram] This post has no file number {index}')
    file_url, meta = files[index - 1]
    shortcode = _shortcode(url)
    os.makedirs(folder, exist_ok=True)
    target = os.path.join(folder, f'{shortcode}_{index}.{meta["extension"]}')
    part = target + '.part'
    try:
        with ydl.urlopen(Request(file_url, headers={'Referer': 'https://www.instagram.com/'})) as response, \
                open(part, 'wb') as out:
            while chunk := response.read(1 << 16):
                out.write(chunk)
    except Exception as e:
        _fail(f'unable to download the file: {e}')
    os.replace(part, target)
    print(target)


if __name__ == '__main__':
    main(sys.argv[1:])

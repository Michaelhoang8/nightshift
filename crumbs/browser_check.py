"""Plays "Half a cent" like a person would, on a computer and on a phone.

python -m http.server 8000 -d site &
python crumbs/browser_check.py http://localhost:8000/half-a-cent.html
FILM=docs/media/half-a-cent.webp python crumbs/browser_check.py http://localhost:8000/half-a-cent.html
"""

import io
import os
import sys

from playwright.sync_api import sync_playwright

url = sys.argv[1]


def look(browser, width, height):
    page = browser.new_context(viewport={"width": width, "height": height}, reduced_motion="reduce").new_page()
    wrong = []
    page.on("pageerror", lambda e: wrong.append(str(e)))
    page.goto(url)
    page.wait_for_function("document.getElementById('read').textContent")
    for i, says in ((0, "$17,884 to the borrowers"), (1, "$46.90 to the borrowers"), (2, "$18,116 to the lender")):
        page.locator("#buttons button").nth(i).click()
        assert says in page.inner_text("#read"), page.inner_text("#read")
        assert page.locator("#buttons [aria-pressed=true]").count() == 1
    assert page.inner_text("#night") == "$4.927397"
    page.fill("#amount", "365")
    page.fill("#rate", "10")
    assert page.inner_text("#night") == "$0.100000" and page.inner_text("#ways").count("spot on") == 3
    page.fill("#amount", "")
    assert "Try an amount" in page.inner_text("#oops")
    assert page.evaluate("document.documentElement.scrollWidth") <= width
    assert not wrong, wrong


def film(browser, path):
    from PIL import Image

    frames, page = [], browser.new_page(viewport={"width": 1240, "height": 1010})

    def shoot(n, wait=60):
        for _ in range(n):
            frames.append(Image.open(io.BytesIO(page.screenshot(type="jpeg", quality=92))).convert("RGB").resize((860, 700)))
            page.wait_for_timeout(wait)

    page.goto(url)
    page.wait_for_function("document.getElementById('read').textContent")
    page.evaluate("scrollTo(0, 210)")
    page.evaluate("start('down')")
    shoot(34, 90)
    shoot(3)
    page.locator("#buttons button").nth(2).click()
    shoot(34, 90)
    frames[0].save(path, save_all=True, append_images=frames[1:], duration=[140] * (len(frames) - 1) + [2600], loop=0, quality=62, method=5)
    print(path, os.path.getsize(path) // 1024, "KB", len(frames), "frames")


with sync_playwright() as p:
    browser = p.chromium.launch()
    for size in ((1280, 900), (390, 844)):
        look(browser, *size)
        print(f"{size[0]} wide: fine")
    if os.environ.get("FILM"):
        film(browser, os.environ["FILM"])
    browser.close()

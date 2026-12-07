# Notice

`SKILL.md` is vendored from [DietrichGebert/ponytail](https://github.com/DietrichGebert/ponytail),
`skills/ponytail-review/SKILL.md`, at commit `ebd8654c2c627f721eb8f9c0d1bd4090a29f9e10`
(vendored 2026-12-07). The body is unchanged; only the frontmatter is rewritten. See
[ADR 0015](../../../docs/decisions/0015-vendor-ponytail-review.md).

## Re-vendor

1. Fetch both files at the new commit:
   ```bash
   gh api -H "Accept: application/vnd.github.raw" "repos/DietrichGebert/ponytail/contents/skills/ponytail-review/SKILL.md?ref=<sha>"
   gh api -H "Accept: application/vnd.github.raw" "repos/DietrichGebert/ponytail/contents/LICENSE?ref=<sha>"
   ```
2. Diff the fetched body against `SKILL.md` after its frontmatter.
3. Replace the body, keep the local frontmatter, and update the commit and date above.
4. Update the license text below if upstream changed it.

## License

MIT License

Copyright (c) 2026 DietrichGebert

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

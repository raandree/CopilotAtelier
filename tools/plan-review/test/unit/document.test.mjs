import assert from 'node:assert/strict'
import { mkdtempSync, realpathSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { after, describe, it } from 'node:test'

import {
  DocumentRejection,
  documentIdFor,
  hashContent,
  loadDocument,
  loadDocumentSync,
  slugifyHeading,
  splitSections
} from '../../src/document.mjs'

// A read supplies its verifier or is refused, so a test about something else
// has to opt out of heading agreement in the open.
const unverifiedHeadings = () => {}

const temporaryRoots = []

after(() => {
  for (const path of temporaryRoots) rmSync(path, { recursive: true, force: true, maxRetries: 5 })
})

function makeRoot () {
  const path = realpathSync.native(mkdtempSync(join(tmpdir(), 'plan-review-doc-')))
  temporaryRoots.push(path)
  return path
}

const sample = [
  'Intro paragraph before any heading.',
  '',
  '# Purpose',
  '',
  'Ship a thing.',
  '',
  '## Scope',
  '',
  'In scope.',
  '',
  '## Scope',
  '',
  'A duplicate heading on purpose.',
  ''
].join('\n')

describe('slugifyHeading', () => {
  it('produces a stable ascii slug', () => {
    assert.equal(slugifyHeading('Design options and recommendation'), 'design-options-and-recommendation')
  })

  it('collapses punctuation instead of dropping the heading', () => {
    assert.equal(slugifyHeading('Rollback / migration!'), 'rollback-migration')
  })

  it('falls back to a placeholder for a symbol-only heading', () => {
    assert.equal(slugifyHeading('***'), 'section')
  })
})

describe('splitSections', () => {
  it('captures the preamble before the first heading', () => {
    const sections = splitSections(sample)

    assert.equal(sections[0].key, 'preamble')
    assert.equal(sections[0].level, 0)
    assert.match(sections[0].body, /Intro paragraph/)
  })

  it('disambiguates duplicate headings with an occurrence ordinal', () => {
    const keys = splitSections(sample).map((section) => section.key)

    assert.deepEqual(keys, ['preamble', 'purpose', 'scope', 'scope-2'])
  })

  it('hashes section bodies so an edit is detectable', () => {
    const before = splitSections(sample)
    const after = splitSections(sample.replace('In scope.', 'In scope, revised.'))

    const beforeScope = before.find((section) => section.key === 'scope')
    const afterScope = after.find((section) => section.key === 'scope')

    assert.equal(beforeScope.key, afterScope.key)
    assert.notEqual(beforeScope.hash, afterScope.hash)
  })

  it('ignores headings inside fenced code blocks', () => {
    const withFence = [
      '# Real',
      '',
      '```text',
      '# Not a heading',
      '```',
      ''
    ].join('\n')

    assert.deepEqual(splitSections(withFence).map((section) => section.key), ['real'])
  })

  it('returns a single preamble section for a document with no headings', () => {
    const sections = splitSections('Just prose.\n')

    assert.equal(sections.length, 1)
    assert.equal(sections[0].key, 'preamble')
  })
})

/*
  The renderer accepts every heading form CommonMark defines. A form the
  splitter does not recognise is swallowed into the preceding section, so a
  comment about it is stored against the previous heading. These cases bind the
  splitter to the forms the reader actually sees.
*/
describe('splitSections heading forms', () => {
  it('splits at an ATX heading indented by one to three spaces', () => {
    const sections = splitSections('# Alpha\n\nBody.\n\n   ## Indented\n\nMore.\n')

    assert.deepEqual(sections.map((section) => section.key), ['alpha', 'indented'])
    assert.equal(sections[1].heading, 'Indented')
    assert.equal(sections[1].level, 2)
  })

  it('does not split at an ATX heading indented by four spaces', () => {
    const sections = splitSections('# Alpha\n\nBody.\n\n    # Code block\n')

    assert.deepEqual(sections.map((section) => section.key), ['alpha'])
  })

  it('splits at a setext heading underlined with equals signs', () => {
    const sections = splitSections('# Alpha\n\nBody.\n\nSetext title\n======\n\nMore.\n')

    assert.deepEqual(sections.map((section) => section.key), ['alpha', 'setext-title'])
    assert.equal(sections[1].heading, 'Setext title')
    assert.equal(sections[1].level, 1)
    assert.match(sections[1].body, /More\./)
    assert.ok(!sections[0].body.includes('Setext title'))
  })

  it('splits at a setext heading underlined with dashes', () => {
    const sections = splitSections('# Alpha\n\nBody.\n\nSecond level\n---\n\nMore.\n')

    assert.deepEqual(sections.map((section) => section.key), ['alpha', 'second-level'])
    assert.equal(sections[1].level, 2)
  })

  it('treats a dash rule after a blank line as a thematic break, not a heading', () => {
    const sections = splitSections('# Alpha\n\nBody.\n\n---\n\nMore.\n')

    assert.deepEqual(sections.map((section) => section.key), ['alpha'])
  })

  it('ignores a setext underline inside a fenced code block', () => {
    const sections = splitSections('# Alpha\n\n```text\nNot a heading\n===\n```\n')

    assert.deepEqual(sections.map((section) => section.key), ['alpha'])
  })

  it('does not treat a closing fence as setext heading content', () => {
    const sections = splitSections('# Alpha\n\n```text\ncode\n```\n---\n\nMore.\n')

    assert.deepEqual(sections.map((section) => section.key), ['alpha'])
  })

  it('does not treat a list item as setext heading content', () => {
    const sections = splitSections('# Alpha\n\n- item\n---\n\nMore.\n')

    assert.deepEqual(sections.map((section) => section.key), ['alpha'])
  })

  it('gives duplicate setext headings an occurrence ordinal', () => {
    const sections = splitSections('Risks\n-----\n\nFirst.\n\nRisks\n-----\n\nSecond.\n')

    assert.deepEqual(sections.map((section) => section.key), ['risks', 'risks-2'])
  })

  it('allocates a setext key against every key the document already issued', () => {
    const keys = splitSections('Risks\n-----\n\nFirst.\n\n## Risks\n\nSecond.\n\n## Risks 2\n\nThird.\n')
      .map((section) => section.key)

    assert.equal(keys.length, 3)
    assert.equal(new Set(keys).size, 3, 'a setext heading must not take a key a later heading also claims')
    assert.equal(keys[0], 'risks')
  })

  it('keeps frontmatter out of the section that follows it', () => {
    const sections = splitSections('---\ntitle: Concept\n---\n\n# Purpose\n\nBody.\n')

    assert.equal(sections.at(-1).key, 'purpose')
    assert.ok(!sections.at(-1).body.includes('title: Concept'))
  })

  it('keeps a trailing hash that no whitespace separates from the text', () => {
    const sections = splitSections('## Budget#\n\nBody.\n')

    assert.equal(sections[0].heading, 'Budget#')
    assert.equal(sections[0].key, 'budget')
  })

  it('drops a closing sequence that whitespace separates from the text', () => {
    const sections = splitSections('## Budget ###\n\nBody.\n')

    assert.equal(sections[0].heading, 'Budget')
  })

  it('drops a closing sequence with trailing spaces after it', () => {
    const sections = splitSections('## Budget ##   \n\nBody.\n')

    assert.equal(sections[0].heading, 'Budget')
  })

  it('keeps a hash run that is not at the end of the heading', () => {
    const sections = splitSections('## Budget ## revised\n\nBody.\n')

    assert.equal(sections[0].heading, 'Budget ## revised')
  })

  it('reads a heading that is only a closing sequence as empty', () => {
    const sections = splitSections('## #\n\nBody.\n')

    assert.equal(sections[0].heading, '')
    assert.equal(sections[0].level, 2)
  })

  it('accepts a tab between the opening sequence and the text', () => {
    const sections = splitSections('#\tPurpose\n\nBody.\n')

    assert.equal(sections[0].heading, 'Purpose')
  })

  it('refuses an opening sequence with no separator', () => {
    const sections = splitSections('#Purpose\n\nBody.\n')

    assert.deepEqual(sections.map((section) => section.key), ['preamble'])
  })

  it('refuses more than six opening hashes', () => {
    const sections = splitSections('####### Purpose\n\nBody.\n')

    assert.deepEqual(sections.map((section) => section.key), ['preamble'])
  })
})

describe('hashContent', () => {
  it('is stable and sensitive', () => {
    assert.equal(hashContent('a'), hashContent('a'))
    assert.notEqual(hashContent('a'), hashContent('b'))
    assert.match(hashContent('a'), /^[0-9a-f]{64}$/)
  })
})

describe('documentIdFor', () => {
  it('is an opaque, path-free identifier', () => {
    const id = documentIdFor('C:\\repo\\docs\\concept.md')

    assert.match(id, /^[0-9a-f]{16}$/)
    assert.ok(!id.includes('concept'))
  })
})

describe('loadDocument', () => {
  it('reports a revision hash, size and section list', async () => {
    const root = makeRoot()
    const file = join(root, 'concept.md')
    writeFileSync(file, sample, 'utf8')

    const document = await loadDocument({ root, path: file, verifyHeadings: unverifiedHeadings })

    assert.equal(document.revision.hash, hashContent(sample))
    assert.equal(document.revision.size, Buffer.byteLength(sample, 'utf8'))
    assert.equal(document.title, 'Purpose')
    assert.equal(document.sections.length, 4)
    assert.equal(document.id, documentIdFor(document.path))
  })

  it('refuses a document larger than the byte bound', async () => {
    const root = makeRoot()
    const file = join(root, 'big.md')
    writeFileSync(file, 'x'.repeat(4096), 'utf8')

    await assert.rejects(
      () => loadDocument({ root, path: file, maxBytes: 1024, verifyHeadings: unverifiedHeadings }),
      (error) => error instanceof DocumentRejection && error.reason === 'too-large'
    )
  })

  it('refuses a document that is not Markdown', async () => {
    const root = makeRoot()
    const file = join(root, 'concept.exe')
    writeFileSync(file, 'MZ', 'utf8')

    await assert.rejects(
      () => loadDocument({ root, path: file, verifyHeadings: unverifiedHeadings }),
      (error) => error instanceof DocumentRejection && error.reason === 'unsupported-type'
    )
  })

  it('re-reads the file so a mutation between loads changes the revision', async () => {
    const root = makeRoot()
    const file = join(root, 'concept.md')
    writeFileSync(file, sample, 'utf8')

    const first = await loadDocument({ root, path: file, verifyHeadings: unverifiedHeadings })
    writeFileSync(file, `${sample}\n## Added\n\nMore.\n`, 'utf8')
    const second = await loadDocument({ root, path: file, verifyHeadings: unverifiedHeadings })

    assert.notEqual(first.revision.hash, second.revision.hash)
    assert.equal(first.id, second.id)
  })
})

/*
  The verifier is what keeps a comment from anchoring to text the reader never
  saw. An optional hook makes "nobody passed one" indistinguishable from "this
  read is deliberately unverified", so the argument is mandatory.
*/
describe('heading verification contract', () => {
  function fixture () {
    const root = makeRoot()
    const file = join(root, 'concept.md')
    writeFileSync(file, sample, 'utf8')

    return { root, file }
  }

  it('refuses a read that supplies no heading verifier', async () => {
    const { root, file } = fixture()

    await assert.rejects(
      () => loadDocument({ root, path: file }),
      (error) => error instanceof TypeError && /heading verifier/.test(error.message)
    )

    assert.throws(
      () => loadDocumentSync({ root, path: file }),
      (error) => error instanceof TypeError && /heading verifier/.test(error.message)
    )
  })

  it('hands the verifier the markdown and the sections it split', async () => {
    const { root, file } = fixture()
    let seen = null

    await loadDocument({
      root,
      path: file,
      verifyHeadings: (markdown, sections) => { seen = { markdown, sections } }
    })

    assert.equal(seen.markdown, sample)
    assert.deepEqual(seen.sections.map((section) => section.key), ['preamble', 'purpose', 'scope', 'scope-2'])
  })

  it('propagates a verifier rejection instead of returning the document', async () => {
    const { root, file } = fixture()

    await assert.rejects(
      () => loadDocument({
        root,
        path: file,
        verifyHeadings: () => { throw new DocumentRejection('ambiguous', 'heading-structure') }
      }),
      (error) => error instanceof DocumentRejection && error.reason === 'heading-structure'
    )
  })
})

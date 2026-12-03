#!/usr/bin/env python3
# Makes Tests/CiteCheckerTests/Fixtures/"Skeleton with Authorities.docx", for the tests and for pictures of the report: a
# skeleton citing real judgments, with one of each thing the authorities checker should flag (a wrong name, a
# pinpoint past the end, a quotation at another paragraph, a misquote, a case not on Find Case Law, a year before the
# court existed, a law report traced to its judgment by name, a citation in a form it doesn't know) beside
# citations that are right, in numbered paragraphs, a Quote paragraph and a footnote. The
# judgments it cites are fixtures in Tests/CiteKitTests/Fixtures. Standard library only.
import os
import zipfile

W = ('xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
     'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"')
HEAD = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'


def r(text, props=""):
    return f'<w:r>{f"<w:rPr>{props}</w:rPr>" if props else ""}<w:t xml:space="preserve">{text}</w:t></w:r>'


def i(text):
    return r(text, "<w:i/>")


def p(inner, style=None, numbered=False):
    ppr = (f'<w:pStyle w:val="{style}"/>' if style else "")
    if numbered:
        ppr += '<w:numPr><w:ilvl w:val="0"/><w:numId w:val="1"/></w:numPr>'
    return f'<w:p>{f"<w:pPr>{ppr}</w:pPr>" if ppr else ""}{inner}</w:p>'


def note(n):
    return f'<w:r><w:rPr><w:rStyle w:val="FootnoteReference"/></w:rPr><w:footnoteReference w:id="{n}"/></w:r>'


body = "".join([
    p(r("SKELETON ARGUMENT ON BEHALF OF THE CLAIMANT"), "Title"),
    p(r("The claimant relies on ") + i("Triple Point Technology, Inc v PTT Public Company Ltd")
      + r(" [2021] UKSC 29 at [1], where the court described “an appeal concerning a software contract”."), numbered=True),
    p(r("The defendant’s reliance on ") + i("Smith v Jones") + r(" [2021] UKSC 29 is misplaced."), numbered=True),
    p(r("In ") + i("Hughes Jarvis Ltd v Searle") + r(" [2019] EWCA Civ 1 at [400], the court refused permission.")
      + note(2), numbered=True),
    p(r("Lady Arden said in ") + i("Triple Point Technology, Inc v PTT Public Company Ltd") + r(" [2021] UKSC 29 at [3]:"),
      numbered=True),
    p(r("This is an appeal concerning a software contract which provides for the implementation and provision of a "
        "software-based business system."), "Quote"),
    p(r("And in ") + i("Triple Point") + r(" (above) at [1] the court spoke of “an appeal concerning a hardware contract "
        "which provides for the implementation”."), numbered=True),
    p(r("See also ") + i("Brown v Green") + r(" [2017] UKSC 67 at [4]."), numbered=True),
    p(i("Jones v Kaney") + r(" [2005] UKSC 13 is not to the contrary."), numbered=True),
    p(r("The orthodox test remains that in ") + i("Caparo Industries plc v Dickman") + r(" [1990] 2 AC 605."),
      numbered=True),
    p(r("The contract is to be read as a whole: ") + i("Triple Point Technology, Inc v PTT Public Company Ltd")
      + r(" [2021] 1 WLR 100 at [2]."), numbered=True),
    p(r("Delay is no answer: ") + i("Brown v Green") + r(" [2024] CILL 3500."), numbered=True),
])

styles = f'''{HEAD}<w:styles {W}>
<w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii="Times New Roman" w:hAnsi="Times New Roman"/><w:sz w:val="24"/>
</w:rPr></w:rPrDefault><w:pPrDefault><w:pPr><w:spacing w:after="240" w:line="360" w:lineRule="auto"/><w:jc w:val="both"/>
</w:pPr></w:pPrDefault></w:docDefaults>
<w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style>
<w:style w:type="paragraph" w:styleId="Title"><w:name w:val="Title"/><w:basedOn w:val="Normal"/>
<w:pPr><w:jc w:val="center"/></w:pPr><w:rPr><w:b/></w:rPr></w:style>
<w:style w:type="paragraph" w:styleId="Quote"><w:name w:val="Quote"/><w:basedOn w:val="Normal"/>
<w:pPr><w:ind w:left="1440" w:right="720"/><w:spacing w:line="240" w:lineRule="auto"/></w:pPr></w:style>
<w:style w:type="paragraph" w:styleId="FootnoteText"><w:name w:val="footnote text"/><w:basedOn w:val="Normal"/>
<w:pPr><w:spacing w:after="0" w:line="240" w:lineRule="auto"/></w:pPr><w:rPr><w:sz w:val="20"/></w:rPr></w:style>
<w:style w:type="character" w:styleId="FootnoteReference"><w:name w:val="footnote reference"/>
<w:rPr><w:vertAlign w:val="superscript"/></w:rPr></w:style>
</w:styles>'''

numbering = f'''{HEAD}<w:numbering {W}>
<w:abstractNum w:abstractNumId="0"><w:lvl w:ilvl="0"><w:start w:val="1"/><w:numFmt w:val="decimal"/>
<w:lvlText w:val="%1."/><w:lvlJc w:val="left"/><w:pPr><w:ind w:left="720" w:hanging="720"/></w:pPr></w:lvl></w:abstractNum>
<w:num w:numId="1"><w:abstractNumId w:val="0"/></w:num>
</w:numbering>'''

footnotes = f'''{HEAD}<w:footnotes {W}>
<w:footnote w:type="separator" w:id="-1"><w:p><w:r><w:separator/></w:r></w:p></w:footnote>
<w:footnote w:type="continuationSeparator" w:id="0"><w:p><w:r><w:continuationSeparator/></w:r></w:p></w:footnote>
<w:footnote w:id="2"><w:p><w:pPr><w:pStyle w:val="FootnoteText"/></w:pPr><w:r><w:rPr><w:rStyle w:val="FootnoteReference"/>
</w:rPr><w:footnoteRef/></w:r><w:r><w:t xml:space="preserve"> Compare </w:t></w:r><w:r><w:rPr><w:i/></w:rPr>
<w:t xml:space="preserve">Transworld Payment Solutions UK Ltd v First Curaçao International Bank NV</w:t></w:r>
<w:r><w:t xml:space="preserve"> [2026] EWCA Civ 1375 at [2].</w:t></w:r></w:p></w:footnote>
</w:footnotes>'''

R = "http://schemas.openxmlformats.org/officeDocument/2006/relationships/"
WML = "application/vnd.openxmlformats-officedocument.wordprocessingml."
parts = [
    ("styles.xml", R + "styles", WML + "styles+xml", styles),
    ("numbering.xml", R + "numbering", WML + "numbering+xml", numbering),
    ("footnotes.xml", R + "footnotes", WML + "footnotes+xml", footnotes),
]
types = (f'{HEAD}<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
         '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
         '<Default Extension="xml" ContentType="application/xml"/>'
         f'<Override PartName="/word/document.xml" ContentType="{WML}document.main+xml"/>'
         + "".join(f'<Override PartName="/word/{name}" ContentType="{ct}"/>' for name, _, ct, _ in parts)
         + '</Types>')
document_rels = (f'{HEAD}<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
                 + "".join(f'<Relationship Id="rId{n + 1}" Type="{t}" Target="{name}"/>'
                           for n, (name, t, _, _) in enumerate(parts))
                 + '</Relationships>')
package_rels = (f'{HEAD}<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
                f'<Relationship Id="rId1" Type="{R}officeDocument" Target="word/document.xml"/></Relationships>')

out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Tests", "CiteCheckerTests", "Fixtures",
                   "Skeleton with Authorities.docx")
with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
    z.writestr("[Content_Types].xml", types)
    z.writestr("_rels/.rels", package_rels)
    z.writestr("word/document.xml", f"{HEAD}<w:document {W}><w:body>{body}</w:body></w:document>")
    z.writestr("word/_rels/document.xml.rels", document_rels)
    for name, _, _, xml in parts:
        z.writestr("word/" + name, xml)
print(out)

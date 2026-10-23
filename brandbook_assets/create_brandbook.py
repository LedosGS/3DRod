from pathlib import Path

from PIL import Image, ImageDraw
from docx import Document
from docx.enum.table import WD_CELL_VERTICAL_ALIGNMENT, WD_TABLE_ALIGNMENT
from docx.enum.text import WD_ALIGN_PARAGRAPH
from docx.oxml import OxmlElement
from docx.oxml.ns import qn
from docx.shared import Inches, Pt, RGBColor


ROOT = Path(r"D:\курсач")
ASSETS = ROOT / "brandbook_assets"
OUTPUT = ROOT / "brandbook_3drod.docx"

COLORS = {
    "paper": "F7F9FC",
    "white": "FFFFFF",
    "blue": "2F6FDB",
    "blue_deep": "183153",
    "orange": "F47735",
    "blue_soft": "E8F1FF",
    "orange_soft": "FFF1E8",
    "ink": "1C2D46",
    "muted": "64748B",
    "line": "D9E2EF",
}


def rgb(hex_color):
    return RGBColor.from_string(hex_color)


def set_run(run, size=10, color=None, bold=False, font="Arial", italic=False):
    run.font.name = font
    run._element.get_or_add_rPr().rFonts.set(qn("w:ascii"), font)
    run._element.get_or_add_rPr().rFonts.set(qn("w:hAnsi"), font)
    run.font.size = Pt(size)
    run.font.bold = bold
    run.font.italic = italic
    if color:
        run.font.color.rgb = rgb(color)
    return run


def style_paragraph(paragraph, before=0, after=5, line=1.08, alignment=None):
    fmt = paragraph.paragraph_format
    fmt.space_before = Pt(before)
    fmt.space_after = Pt(after)
    fmt.line_spacing = line
    if alignment is not None:
        paragraph.alignment = alignment
    return paragraph


def add_text(paragraph, text, size=10, color=None, bold=False, italic=False):
    return set_run(paragraph.add_run(text), size=size, color=color, bold=bold, italic=italic)


def shade_cell(cell, fill):
    tc_pr = cell._tc.get_or_add_tcPr()
    shd = tc_pr.find(qn("w:shd"))
    if shd is None:
        shd = OxmlElement("w:shd")
        tc_pr.append(shd)
    shd.set(qn("w:fill"), fill)


def set_cell_margins(cell, top=130, start=150, bottom=130, end=150):
    tc = cell._tc
    tc_pr = tc.get_or_add_tcPr()
    tc_mar = tc_pr.first_child_found_in("w:tcMar")
    if tc_mar is None:
        tc_mar = OxmlElement("w:tcMar")
        tc_pr.append(tc_mar)
    for edge, value in (("top", top), ("start", start), ("bottom", bottom), ("end", end)):
        node = tc_mar.find(qn(f"w:{edge}"))
        if node is None:
            node = OxmlElement(f"w:{edge}")
            tc_mar.append(node)
        node.set(qn("w:w"), str(value))
        node.set(qn("w:type"), "dxa")


def set_table_borders(table, color="FFFFFF", size="0"):
    tbl_pr = table._tbl.tblPr
    borders = tbl_pr.first_child_found_in("w:tblBorders")
    if borders is None:
        borders = OxmlElement("w:tblBorders")
        tbl_pr.append(borders)
    for edge in ("top", "left", "bottom", "right", "insideH", "insideV"):
        tag = qn(f"w:{edge}")
        element = borders.find(tag)
        if element is None:
            element = OxmlElement(f"w:{edge}")
            borders.append(element)
        element.set(qn("w:val"), "single" if size != "0" else "nil")
        element.set(qn("w:sz"), size)
        element.set(qn("w:color"), color)


def prepare_table(table, widths=None):
    table.alignment = WD_TABLE_ALIGNMENT.CENTER
    table.autofit = False
    set_table_borders(table)
    if widths:
        for row in table.rows:
            for index, width in enumerate(widths):
                row.cells[index].width = Inches(width)
    for row in table.rows:
        for cell in row.cells:
            cell.vertical_alignment = WD_CELL_VERTICAL_ALIGNMENT.CENTER
            set_cell_margins(cell)
    return table


def add_section_title(doc, number, title, subtitle=None):
    p = doc.add_paragraph()
    style_paragraph(p, before=0, after=2)
    add_text(p, number, size=9, color=COLORS["orange"], bold=True)
    add_text(p, "  /  ", size=9, color=COLORS["muted"])
    add_text(p, title, size=23, color=COLORS["blue_deep"], bold=True)
    if subtitle:
        p2 = doc.add_paragraph()
        style_paragraph(p2, after=10)
        add_text(p2, subtitle, size=10, color=COLORS["muted"])
    return p


def add_card(cell, title, body, fill=COLORS["blue_soft"], accent=COLORS["blue"]):
    shade_cell(cell, fill)
    set_cell_margins(cell, top=160, start=180, bottom=150, end=180)
    p = cell.paragraphs[0]
    style_paragraph(p, after=5)
    add_text(p, title, size=11, color=accent, bold=True)
    p2 = cell.add_paragraph()
    style_paragraph(p2, after=0, line=1.12)
    add_text(p2, body, size=9.5, color=COLORS["ink"])


def make_brand_mark(path):
    image = Image.new("RGBA", (960, 300), (255, 255, 255, 0))
    draw = ImageDraw.Draw(image)
    blue = "#2F6FDB"
    deep = "#183153"
    orange = "#F47735"
    pale = "#E8F1FF"

    # A softly shaded round beam with a visible circular end face.
    draw.rounded_rectangle((105, 105, 830, 195), radius=45, fill="#DCE8FB")
    draw.rounded_rectangle((125, 119, 820, 181), radius=31, fill=blue)
    draw.rounded_rectangle((155, 125, 785, 139), radius=7, fill="#6EA1F2")
    draw.ellipse((72, 105, 174, 195), fill="#BFD3F4", outline=deep, width=7)
    draw.ellipse((91, 121, 156, 179), fill="#EEF4FF", outline=blue, width=5)
    draw.ellipse((111, 137, 136, 162), fill=blue)
    for x in (330, 575, 780):
        draw.ellipse((x - 14, 134, x + 14, 162), fill="#FFFFFF", outline=deep, width=5)
        draw.ellipse((x - 5, 143, x + 5, 153), fill=deep)

    draw.line((456, 30, 456, 104), fill=orange, width=15)
    draw.polygon(((427, 90), (485, 90), (456, 121)), fill=orange)
    draw.rounded_rectangle((415, 50, 497, 66), radius=8, fill="#FFD8C4")
    draw.arc((672, 49, 806, 164), start=38, end=310, fill=orange, width=11)
    draw.polygon(((773, 145), (808, 160), (782, 180)), fill=orange)
    draw.line((100, 228, 810, 228), fill="#D9E2EF", width=5)
    draw.ellipse((90, 217, 112, 239), fill=orange)
    draw.ellipse((799, 217, 821, 239), fill=orange)
    image.save(path)


def add_inline_image(doc, path, width, alt_text):
    p = doc.add_paragraph()
    style_paragraph(p, before=2, after=3, alignment=WD_ALIGN_PARAGRAPH.CENTER)
    shape = p.add_run().add_picture(str(path), width=Inches(width))
    shape._inline.docPr.set("descr", alt_text)
    return p


def add_caption(doc, text):
    p = doc.add_paragraph()
    style_paragraph(p, after=7, alignment=WD_ALIGN_PARAGRAPH.CENTER)
    add_text(p, text, size=8.5, color=COLORS["muted"], italic=True)


def add_footer(section):
    footer = section.footer
    p = footer.paragraphs[0]
    style_paragraph(p, after=0)
    add_text(p, "3DRod", size=8, color=COLORS["blue_deep"], bold=True)
    add_text(p, "    Брендбук  ·  Концепция 01", size=8, color=COLORS["muted"])


def configure_document(doc):
    section = doc.sections[0]
    section.page_width = Inches(8.27)
    section.page_height = Inches(11.69)
    section.top_margin = Inches(0.60)
    section.bottom_margin = Inches(0.58)
    section.left_margin = Inches(0.65)
    section.right_margin = Inches(0.65)
    section.header_distance = Inches(0.25)
    section.footer_distance = Inches(0.25)
    add_footer(section)

    normal = doc.styles["Normal"]
    normal.font.name = "Arial"
    normal._element.rPr.rFonts.set(qn("w:ascii"), "Arial")
    normal._element.rPr.rFonts.set(qn("w:hAnsi"), "Arial")
    normal.font.size = Pt(10)
    normal.font.color.rgb = rgb(COLORS["ink"])
    normal.paragraph_format.space_after = Pt(5)
    normal.paragraph_format.line_spacing = 1.08


def build_document():
    mark_path = ASSETS / "brand_mark.png"
    make_brand_mark(mark_path)

    doc = Document()
    configure_document(doc)

    # Cover
    top = doc.add_table(rows=1, cols=2)
    prepare_table(top, widths=[1.25, 5.72])
    shade_cell(top.cell(0, 0), COLORS["blue_soft"])
    set_cell_margins(top.cell(0, 0), top=80, start=90, bottom=80, end=90)
    p = top.cell(0, 0).paragraphs[0]
    style_paragraph(p, after=0, alignment=WD_ALIGN_PARAGRAPH.CENTER)
    p.add_run().add_picture(str(mark_path), width=Inches(1.05))
    shade_cell(top.cell(0, 1), COLORS["paper"])
    p = top.cell(0, 1).paragraphs[0]
    style_paragraph(p, after=3)
    add_text(p, "3DRod", size=25, color=COLORS["blue_deep"], bold=True)
    p2 = top.cell(0, 1).add_paragraph()
    style_paragraph(p2, after=0)
    add_text(p2, "ВИЗУАЛЬНАЯ СИСТЕМА  /  2026", size=9, color=COLORS["orange"], bold=True)

    p = doc.add_paragraph()
    style_paragraph(p, before=35, after=8)
    add_text(p, "Механика\nстановится видимой.", size=31, color=COLORS["blue_deep"], bold=True)
    p = doc.add_paragraph()
    style_paragraph(p, after=22)
    add_text(
        p,
        "Брендбук приложения для построения круглых стержней, задания объёмных нагрузок и чтения результатов расчёта.",
        size=13,
        color=COLORS["muted"],
    )

    banner = doc.add_table(rows=1, cols=3)
    prepare_table(banner, widths=[2.32, 2.32, 2.32])
    for index, (title, fill, accent) in enumerate(
        [
            ("ГЕОМЕТРИЯ", COLORS["blue_soft"], COLORS["blue"]),
            ("НАГРУЗКА", COLORS["orange_soft"], COLORS["orange"]),
            ("РЕЗУЛЬТАТ", COLORS["paper"], COLORS["blue_deep"]),
        ]
    ):
        cell = banner.cell(0, index)
        shade_cell(cell, fill)
        p = cell.paragraphs[0]
        style_paragraph(p, after=0, alignment=WD_ALIGN_PARAGRAPH.CENTER)
        add_text(p, title, size=9, color=accent, bold=True)

    p = doc.add_paragraph()
    style_paragraph(p, before=35, after=5)
    add_text(p, "Круглая геометрия. Объёмные воздействия. Понятная механика.", size=14, color=COLORS["blue_deep"], bold=True)
    p = doc.add_paragraph()
    style_paragraph(p, after=0)
    add_text(p, "Концепция бренда и интерфейса учебного приложения по вычислительной механике.", size=10, color=COLORS["muted"])

    doc.add_page_break()

    # Brand platform and visual system
    add_section_title(doc, "01", "Основа бренда", "Спокойная инженерная точность в дружелюбной цифровой среде.")

    cards = doc.add_table(rows=2, cols=2)
    prepare_table(cards, widths=[3.43, 3.43])
    add_card(cards.cell(0, 0), "Суть", "Связать круглую геометрию, нагрузки и поведение стержня в одной объёмной модели.", COLORS["blue_soft"], COLORS["blue"])
    add_card(cards.cell(0, 1), "Обещание", "От параметров стержня - к наглядному представлению о его работе.", COLORS["orange_soft"], COLORS["orange"])
    add_card(cards.cell(1, 0), "Характер", "Точный, спокойный и объёмный. Сложная механика объясняется ясными формами и понятными обозначениями.", COLORS["paper"], COLORS["blue_deep"])
    add_card(cards.cell(1, 1), "Аудитория", "Студенты и преподаватели вычислительной механики, которым нужно собирать и разбирать стержневые схемы.", COLORS["paper"], COLORS["blue_deep"])

    p = doc.add_paragraph()
    style_paragraph(p, before=13, after=6)
    add_text(p, "Знак и словесная часть", size=14, color=COLORS["blue_deep"], bold=True)
    logo_table = doc.add_table(rows=1, cols=2)
    prepare_table(logo_table, widths=[1.5, 5.36])
    shade_cell(logo_table.cell(0, 0), COLORS["paper"])
    p = logo_table.cell(0, 0).paragraphs[0]
    style_paragraph(p, after=0, alignment=WD_ALIGN_PARAGRAPH.CENTER)
    p.add_run().add_picture(str(mark_path), width=Inches(1.25))
    shade_cell(logo_table.cell(0, 1), COLORS["white"])
    p = logo_table.cell(0, 1).paragraphs[0]
    style_paragraph(p, after=4)
    add_text(p, "3DRod", size=21, color=COLORS["blue_deep"], bold=True)
    p = logo_table.cell(0, 1).add_paragraph()
    style_paragraph(p, after=0)
    add_text(p, "Круглый стержень, узлы, сила и момент формируют знак 3DRod.", size=9.5, color=COLORS["muted"])

    p = doc.add_paragraph()
    style_paragraph(p, before=13, after=6)
    add_text(p, "Цветовая палитра", size=14, color=COLORS["blue_deep"], bold=True)
    palette = doc.add_table(rows=2, cols=3)
    prepare_table(palette, widths=[2.28, 2.28, 2.28])
    swatches = [
        ("Стержень / Q", COLORS["blue"], "#2F6FDB", "FFFFFF"),
        ("Нагрузка / M", COLORS["orange"], "#F47735", "FFFFFF"),
        ("Текст / опоры", COLORS["blue_deep"], "#183153", "FFFFFF"),
        ("Фон", COLORS["paper"], "#F7F9FC", COLORS["ink"]),
        ("Мягкий синий", COLORS["blue_soft"], "#E8F1FF", COLORS["blue_deep"]),
        ("Мягкий оранжевый", COLORS["orange_soft"], "#FFF1E8", COLORS["blue_deep"]),
    ]
    for idx, (name, fill, hex_value, text_color) in enumerate(swatches):
        cell = palette.cell(idx // 3, idx % 3)
        shade_cell(cell, fill)
        p = cell.paragraphs[0]
        style_paragraph(p, after=2)
        add_text(p, name, size=9, color=text_color, bold=True)
        p = cell.add_paragraph()
        style_paragraph(p, after=0)
        add_text(p, hex_value, size=8, color=text_color)

    p = doc.add_paragraph()
    style_paragraph(p, before=12, after=4)
    add_text(p, "Типографика и форма", size=14, color=COLORS["blue_deep"], bold=True)
    p = doc.add_paragraph()
    style_paragraph(p, after=5)
    add_text(p, "Интерфейс: Inter, резервный шрифт - Segoe UI. В учебных документах допустим Arial. Заголовки короткие и плотные; числовые значения и единицы всегда читаются вместе.", size=9.5, color=COLORS["ink"])

    tokens = doc.add_table(rows=1, cols=3)
    prepare_table(tokens, widths=[2.28, 2.28, 2.28])
    for i, (head, body) in enumerate([
        ("8 px", "базовый шаг отступов"),
        ("12 px", "радиус карточек"),
        ("Мягкая тень", "глубина без тяжести"),
    ]):
        cell = tokens.cell(0, i)
        shade_cell(cell, COLORS["paper"])
        p = cell.paragraphs[0]
        style_paragraph(p, after=3)
        add_text(p, head, size=10, color=COLORS["orange"] if i == 2 else COLORS["blue"], bold=True)
        p = cell.add_paragraph()
        style_paragraph(p, after=0)
        add_text(p, body, size=8.5, color=COLORS["muted"])

    doc.add_page_break()

    # Model editor concept
    add_section_title(doc, "02", "Построение модели", "Экран, на котором геометрия и воздействия читаются до расчёта.")
    p = doc.add_paragraph()
    style_paragraph(p, after=8)
    add_text(p, "Рабочая область делится на три устойчивые зоны: дерево модели слева, объёмный вид по центру, параметры выбранного элемента справа.", size=10, color=COLORS["ink"])
    add_inline_image(doc, ASSETS / "3drod_editor.png", 6.95, "Концепт редактора 3DRod: круглый стержень, объёмные силы, момент и опоры.")
    add_caption(doc, "3DRod: круглое сечение, объёмные воздействия и опоры в едином 3D-редакторе.")

    guide = doc.add_table(rows=1, cols=3)
    prepare_table(guide, widths=[2.28, 2.28, 2.28])
    add_card(guide.cell(0, 0), "Стержень", "Гладкий круглый синий объём задаёт конструкцию и её сечение.", COLORS["blue_soft"], COLORS["blue"])
    add_card(guide.cell(0, 1), "Нагрузки", "Объёмные стрелки и дуги момента показывают направление и тип воздействия.", COLORS["orange_soft"], COLORS["orange"])
    add_card(guide.cell(0, 2), "Параметры", "Числа, единицы и выбранный элемент собраны в спокойной боковой панели.", COLORS["paper"], COLORS["blue_deep"])

    p = doc.add_paragraph()
    style_paragraph(p, before=10, after=0)
    add_text(p, "Принцип: цвет поддерживает смысл, но не заменяет подписи, стрелки и тип линии.", size=9, color=COLORS["muted"], italic=True)

    doc.add_page_break()

    # Results concept
    add_section_title(doc, "03", "Расчёт и эпюры", "Результат остаётся связанным с той же геометрией и узлами.")
    p = doc.add_paragraph()
    style_paragraph(p, after=8)
    add_text(p, "Деформированная форма показывается поверх исходного стержня мягким полупрозрачным слоем. Эпюры выровнены по оси и границам участков.", size=10, color=COLORS["ink"])
    add_inline_image(doc, ASSETS / "3drod_results.png", 6.95, "Концепт результатов 3DRod: круглый стержень, 3D-нагрузки, опоры, деформация и эпюры.")
    add_caption(doc, "3DRod: объёмная модель остаётся связанной с деформацией и эпюрами Q и M.")

    semantics = doc.add_table(rows=3, cols=2)
    prepare_table(semantics, widths=[1.65, 5.21])
    rows = [
        ("Синий", "стержень, оси, опоры и эпюра поперечной силы Q"),
        ("Оранжевый", "сосредоточенные и распределённые нагрузки, активный выбор и эпюра момента M"),
        ("Светло-голубой", "деформация, подсветка узла и вторичный геометрический слой"),
    ]
    for i, (label, description) in enumerate(rows):
        cell1, cell2 = semantics.cell(i, 0), semantics.cell(i, 1)
        fill = COLORS["blue_soft"] if i != 1 else COLORS["orange_soft"]
        shade_cell(cell1, fill)
        shade_cell(cell2, COLORS["paper"])
        p = cell1.paragraphs[0]
        style_paragraph(p, after=0)
        add_text(p, label, size=9, color=COLORS["orange"] if i == 1 else COLORS["blue"], bold=True)
        p = cell2.paragraphs[0]
        style_paragraph(p, after=0)
        add_text(p, description, size=9, color=COLORS["ink"])

    p = doc.add_paragraph()
    style_paragraph(p, before=11, after=0)
    add_text(p, "Визуализация должна оставаться мягкой, а расчётные данные - строгими: подписи не перекрывают графики, масштаб деформации обозначен, экстремумы снабжены значениями и единицами.", size=9.5, color=COLORS["muted"])

    doc.core_properties.title = "3DRod — брендбук"
    doc.core_properties.subject = "Айдентика и концепция интерфейса приложения по вычислительной механике"
    doc.core_properties.author = "3DRod"
    doc.save(OUTPUT)
    print(OUTPUT)


if __name__ == "__main__":
    build_document()

from pathlib import Path
from datetime import date

from PIL import Image, ImageDraw, ImageFont
from docx import Document
from docx.enum.section import WD_SECTION
from docx.enum.table import WD_ALIGN_VERTICAL, WD_TABLE_ALIGNMENT
from docx.enum.text import WD_ALIGN_PARAGRAPH
from docx.oxml import OxmlElement
from docx.oxml.ns import qn
from docx.shared import Inches, Pt, RGBColor


ROOT = Path(__file__).resolve().parents[2]
PROJECT = ROOT / "scr1_usb"
OUT = ROOT / "Отчет_USB_CDC_SCR1.docx"
ASSET_DIR = PROJECT / "docs" / "report_assets"
ARCH_PNG = ASSET_DIR / "usb_architecture.png"

NAVY = "17365D"
LIGHT_BLUE = "DCE6F1"
PALE_BLUE = "EDF3F8"
LIGHT_GRAY = "D9D9D9"
PALE_GRAY = "F4F4F4"
BLACK = RGBColor(0, 0, 0)


def set_cell_shading(cell, fill):
    tc_pr = cell._tc.get_or_add_tcPr()
    shd = tc_pr.find(qn("w:shd"))
    if shd is None:
        shd = OxmlElement("w:shd")
        tc_pr.append(shd)
    shd.set(qn("w:fill"), fill)


def set_cell_margins(cell, top=90, start=110, bottom=90, end=110):
    tc = cell._tc
    tc_pr = tc.get_or_add_tcPr()
    tc_mar = tc_pr.first_child_found_in("w:tcMar")
    if tc_mar is None:
        tc_mar = OxmlElement("w:tcMar")
        tc_pr.append(tc_mar)
    for tag, value in (("top", top), ("start", start), ("bottom", bottom), ("end", end)):
        node = tc_mar.find(qn(f"w:{tag}"))
        if node is None:
            node = OxmlElement(f"w:{tag}")
            tc_mar.append(node)
        node.set(qn("w:w"), str(value))
        node.set(qn("w:type"), "dxa")


def set_table_borders(table, color=LIGHT_GRAY, size="6"):
    tbl_pr = table._tbl.tblPr
    borders = tbl_pr.first_child_found_in("w:tblBorders")
    if borders is None:
        borders = OxmlElement("w:tblBorders")
        tbl_pr.append(borders)
    for edge in ("top", "left", "bottom", "right", "insideH", "insideV"):
        element = borders.find(qn(f"w:{edge}"))
        if element is None:
            element = OxmlElement(f"w:{edge}")
            borders.append(element)
        element.set(qn("w:val"), "single")
        element.set(qn("w:sz"), size)
        element.set(qn("w:color"), color)


def repeat_table_header(row):
    tr_pr = row._tr.get_or_add_trPr()
    tbl_header = OxmlElement("w:tblHeader")
    tbl_header.set(qn("w:val"), "true")
    tr_pr.append(tbl_header)


def prevent_row_split(row):
    tr_pr = row._tr.get_or_add_trPr()
    cant_split = OxmlElement("w:cantSplit")
    cant_split.set(qn("w:val"), "true")
    tr_pr.append(cant_split)


def set_run_font(run, name="Aptos", size=None, bold=None, color=BLACK):
    run.font.name = name
    run._element.get_or_add_rPr().rFonts.set(qn("w:ascii"), name)
    run._element.get_or_add_rPr().rFonts.set(qn("w:hAnsi"), name)
    run._element.get_or_add_rPr().rFonts.set(qn("w:eastAsia"), name)
    if size is not None:
        run.font.size = Pt(size)
    if bold is not None:
        run.bold = bold
    run.font.color.rgb = color


def style_paragraph(paragraph, line=1.15, before=0, after=6):
    fmt = paragraph.paragraph_format
    fmt.line_spacing = line
    fmt.space_before = Pt(before)
    fmt.space_after = Pt(after)


def add_body(doc, text, bold_lead=None):
    p = doc.add_paragraph()
    style_paragraph(p, 1.15, 0, 7)
    if bold_lead and text.startswith(bold_lead):
        r1 = p.add_run(bold_lead)
        set_run_font(r1, bold=True)
        r2 = p.add_run(text[len(bold_lead):])
        set_run_font(r2)
    else:
        r = p.add_run(text)
        set_run_font(r)
    return p


def add_bullet(doc, text, level=0):
    p = doc.add_paragraph(style="List Bullet" if level == 0 else "List Bullet 2")
    style_paragraph(p, 1.1, 0, 4)
    r = p.add_run(text)
    set_run_font(r)
    return p


def add_code(doc, text):
    p = doc.add_paragraph()
    style_paragraph(p, 1.0, 4, 8)
    p.paragraph_format.left_indent = Inches(0.25)
    p.paragraph_format.right_indent = Inches(0.25)
    p_pr = p._p.get_or_add_pPr()
    shd = OxmlElement("w:shd")
    shd.set(qn("w:fill"), PALE_GRAY)
    p_pr.append(shd)
    r = p.add_run(text)
    set_run_font(r, "Consolas", 9)
    return p


def add_table(doc, headers, rows, widths=None):
    table = doc.add_table(rows=1, cols=len(headers))
    table.alignment = WD_TABLE_ALIGNMENT.CENTER
    table.autofit = False
    set_table_borders(table)
    hdr = table.rows[0]
    repeat_table_header(hdr)
    prevent_row_split(hdr)
    for idx, value in enumerate(headers):
        cell = hdr.cells[idx]
        set_cell_shading(cell, NAVY)
        set_cell_margins(cell)
        cell.vertical_alignment = WD_ALIGN_VERTICAL.CENTER
        p = cell.paragraphs[0]
        p.alignment = WD_ALIGN_PARAGRAPH.CENTER
        style_paragraph(p, 1.0, 0, 0)
        r = p.add_run(value)
        set_run_font(r, size=9.5, bold=True, color=RGBColor(255, 255, 255))
        if widths:
            cell.width = Inches(widths[idx])
    for ridx, row in enumerate(rows):
        table_row = table.add_row()
        prevent_row_split(table_row)
        cells = table_row.cells
        for idx, value in enumerate(row):
            cell = cells[idx]
            set_cell_margins(cell)
            cell.vertical_alignment = WD_ALIGN_VERTICAL.CENTER
            if ridx % 2:
                set_cell_shading(cell, PALE_BLUE)
            p = cell.paragraphs[0]
            style_paragraph(p, 1.05, 0, 0)
            if idx == 0 and len(headers) > 2:
                p.alignment = WD_ALIGN_PARAGRAPH.CENTER
            r = p.add_run(str(value))
            set_run_font(r, size=9.2)
            if widths:
                cell.width = Inches(widths[idx])
    after = doc.add_paragraph()
    style_paragraph(after, 1.0, 0, 3)
    return table


def add_heading(doc, text, level=1):
    p = doc.add_paragraph(style=f"Heading {level}")
    r = p.add_run(text)
    set_run_font(r, size=16 if level == 1 else 13, bold=True)
    p.paragraph_format.keep_with_next = True
    p.paragraph_format.space_before = Pt(18 if level == 1 else 12)
    p.paragraph_format.space_after = Pt(7)
    return p


def add_page_number(paragraph):
    paragraph.alignment = WD_ALIGN_PARAGRAPH.CENTER
    run = paragraph.add_run()
    fld_char1 = OxmlElement("w:fldChar")
    fld_char1.set(qn("w:fldCharType"), "begin")
    instr_text = OxmlElement("w:instrText")
    instr_text.set(qn("xml:space"), "preserve")
    instr_text.text = " PAGE "
    fld_char2 = OxmlElement("w:fldChar")
    fld_char2.set(qn("w:fldCharType"), "end")
    run._r.extend([fld_char1, instr_text, fld_char2])
    set_run_font(run, size=9)


def load_font(size, bold=False):
    names = [
        Path("C:/Windows/Fonts/seguisb.ttf" if bold else "C:/Windows/Fonts/segoeui.ttf"),
        Path("C:/Windows/Fonts/arialbd.ttf" if bold else "C:/Windows/Fonts/arial.ttf"),
    ]
    for name in names:
        if name.exists():
            return ImageFont.truetype(str(name), size)
    return ImageFont.load_default()


def draw_centered(draw, box, text, font, fill=(20, 20, 20)):
    left, top, right, bottom = box
    bbox = draw.multiline_textbbox((0, 0), text, font=font, spacing=4, align="center")
    width = bbox[2] - bbox[0]
    height = bbox[3] - bbox[1]
    draw.multiline_text(((left + right - width) / 2, (top + bottom - height) / 2),
                        text, font=font, fill=fill, spacing=4, align="center")


def make_architecture_image():
    ASSET_DIR.mkdir(parents=True, exist_ok=True)
    image = Image.new("RGB", (1800, 900), "white")
    draw = ImageDraw.Draw(image)
    title_font = load_font(42, True)
    box_font = load_font(30, True)
    small_font = load_font(25, False)
    draw.text((70, 45), "Архитектура USB CDC в системе SCR1", font=title_font, fill=(0, 0, 0))

    boxes = [
        ((70, 190, 350, 350), "SCR1\nпорт данных AXI4"),
        ((430, 190, 730, 350), "Преобразователь\nAXI4 в AXI Lite"),
        ((810, 190, 1080, 350), "Шинный\nкоммутатор"),
        ((1160, 160, 1700, 380), "scr1_usb_cdc_axi\nрегистры и прерывание"),
        ((1080, 480, 1300, 640), "Очереди\nTX и RX"),
        ((1360, 480, 1580, 640), "USB CDC\nEP0 и EP1"),
        ((1210, 700, 1580, 850), "Пакетный уровень\nPID CRC5 CRC16"),
        ((610, 700, 1030, 850), "Модель ведущего USB\nв тестовом окружении"),
    ]
    for idx, (box, label) in enumerate(boxes):
        fill = (220, 230, 241) if idx not in (4, 5) else (237, 243, 248)
        draw.rounded_rectangle(box, radius=22, fill=fill, outline=(23, 54, 93), width=4)
        draw_centered(draw, box, label, box_font if idx < 4 else small_font)

    def arrow(start, end):
        draw.line([start, end], fill=(23, 54, 93), width=7)
        x, y = end
        draw.polygon([(x, y), (x-24, y-14), (x-24, y+14)], fill=(23, 54, 93))

    arrow((350, 270), (430, 270))
    arrow((730, 270), (810, 270))
    arrow((1080, 270), (1160, 270))
    draw.line([(1430, 380), (1430, 440), (1190, 440), (1190, 480)], fill=(23, 54, 93), width=7)
    draw.polygon([(1190, 480), (1176, 456), (1204, 456)], fill=(23, 54, 93))
    arrow((1300, 560), (1360, 560))
    draw.line([(1470, 640), (1470, 680)], fill=(23, 54, 93), width=7)
    draw.polygon([(1470, 700), (1456, 676), (1484, 676)], fill=(23, 54, 93))
    draw.line([(1210, 775), (1030, 775)], fill=(23, 54, 93), width=7)
    draw.polygon([(1030, 775), (1054, 761), (1054, 789)], fill=(23, 54, 93))
    draw.text((1180, 405), "адрес 0x40002000", font=small_font, fill=(50, 50, 50))
    draw.text((1040, 735), "байты пакетов USB", font=small_font, fill=(50, 50, 50))
    image.save(ARCH_PNG)


def configure_styles(doc):
    normal = doc.styles["Normal"]
    normal.font.name = "Aptos"
    normal._element.rPr.rFonts.set(qn("w:ascii"), "Aptos")
    normal._element.rPr.rFonts.set(qn("w:hAnsi"), "Aptos")
    normal.font.size = Pt(11)
    normal.font.color.rgb = BLACK
    for name in ("Title", "Subtitle", "Heading 1", "Heading 2"):
        style = doc.styles[name]
        style.font.name = "Aptos Display" if name != "Subtitle" else "Aptos"
        style._element.rPr.rFonts.set(qn("w:ascii"), style.font.name)
        style._element.rPr.rFonts.set(qn("w:hAnsi"), style.font.name)
        style.font.color.rgb = BLACK
    doc.styles["Title"].font.size = Pt(26)
    doc.styles["Title"].font.bold = True
    title_ppr = doc.styles["Title"]._element.get_or_add_pPr()
    title_border = title_ppr.find(qn("w:pBdr"))
    if title_border is not None:
        title_ppr.remove(title_border)


def build_report():
    make_architecture_image()
    doc = Document()
    configure_styles(doc)
    section = doc.sections[0]
    section.page_width = Inches(8.5)
    section.page_height = Inches(11)
    section.top_margin = Inches(0.75)
    section.bottom_margin = Inches(0.7)
    section.left_margin = Inches(0.8)
    section.right_margin = Inches(0.8)
    add_page_number(section.footer.paragraphs[0])

    doc.core_properties.title = "Отчет о разработке и верификации USB CDC IP модуля для SCR1"
    doc.core_properties.subject = "USB 2.0 Full-Speed CDC ACM и AXI-Lite"
    doc.core_properties.author = "Команда проекта SCR1"

    p = doc.add_paragraph(style="Title")
    p.alignment = WD_ALIGN_PARAGRAPH.CENTER
    p.paragraph_format.space_before = Pt(90)
    p.paragraph_format.space_after = Pt(22)
    r = p.add_run("Отчет о разработке и верификации USB CDC IP модуля для SCR1")
    set_run_font(r, "Aptos Display", 26, True)

    p = doc.add_paragraph()
    p.alignment = WD_ALIGN_PARAGRAPH.CENTER
    style_paragraph(p, 1.2, 0, 10)
    r = p.add_run("Моделируемое USB 2.0 устройство класса виртуального последовательного порта с подключением по AXI Lite")
    set_run_font(r, size=13)

    p = doc.add_paragraph()
    p.alignment = WD_ALIGN_PARAGRAPH.CENTER
    p.paragraph_format.space_before = Pt(180)
    r = p.add_run("Проект SCR1\nВерсия разработки 1.0\n7 октября 2026 года")
    set_run_font(r, size=12)

    doc.add_page_break()

    add_heading(doc, "Результат работы")
    add_body(doc,
        "Разработан и подключён к системе SCR1 функциональный блок USB CDC ACM, то есть USB устройство класса виртуального последовательного порта. Модуль доступен ядру через облегчённую шину AXI Lite по адресу 0x40002000. Он содержит управляющие регистры, очереди передачи и приёма по 128 байт, логику прерываний, управляющую конечную точку EP0 и двунаправленную конечную точку EP1.")
    add_body(doc,
        "Два автоматических тестовых окружения выполнили 96 проверок. Проверены операции AXI Lite, перечисление USB, смена адреса, выдача дескрипторов, конфигурация CDC, передача данных в обоих направлениях, PID, CRC5, CRC16, переключатели DATA0 и DATA1, заполнение очереди, NAK при отсутствии места, STALL для неподдерживаемого запроса и очистка прерываний. Оба моделирования завершились с результатом PASS.")
    add_body(doc,
        "Текущая версия предназначена для моделирования логики устройства и пакетного уровня. Ведущий USB передаёт байты пакетов, включая PID и CRC. Электрические сигналы D+ и D-, SYNC, EOP, кодирование NRZI и вставка битов не входят в эту версию. Эти функции должен выполнять будущий физический интерфейс UTMI или ULPI.")

    add_heading(doc, "Исходное состояние проекта")
    add_body(doc,
        "В исходном проекте ядро SCR1 использовало два ведущих порта AXI4 для памяти команд и данных. Одиночные обращения преобразовывались в AXI Lite и поступали на шинный коммутатор. К нему уже были подключены UART, GPIO и модель ввода вывода для симуляции. USB контроллер отсутствовал.")
    add_body(doc,
        "Для USB выделена область 256 байт с базовым адресом 0x40002000. Область 0x40001000 оставлена свободной для ранее запланированного контроллера прямого доступа к памяти. Число ведомых портов коммутатора увеличено с трёх до четырёх. Прерывание USB подключено к линии 2 контроллера IPIC, после UART на линии 0 и GPIO на линии 1.")

    add_heading(doc, "Архитектура разработанного модуля")
    p = doc.add_paragraph()
    p.alignment = WD_ALIGN_PARAGRAPH.CENTER
    p.paragraph_format.keep_with_next = True
    p.add_run().add_picture(str(ARCH_PNG), width=Inches(6.7))
    cap = doc.add_paragraph()
    cap.alignment = WD_ALIGN_PARAGRAPH.CENTER
    style_paragraph(cap, 1.0, 2, 10)
    r = cap.add_run("Рисунок 1  Подключение USB CDC к SCR1")
    set_run_font(r, size=9, bold=True)

    add_heading(doc, "Состав исходного кода", 2)
    add_table(doc,
        ["Файл", "Строк", "Назначение"],
        [
            ("usb_sync_fifo.sv", "66", "Синхронная параметризуемая очередь байтов"),
            ("usb_cdc_device.sv", "549", "Состояния USB, дескрипторы, EP0, EP1 и запросы CDC"),
            ("scr1_usb_cdc_axi.sv", "314", "Ведомый интерфейс AXI Lite, регистры и прерывания"),
            ("usb_fs_packet_engine.sv", "306", "Разбор и формирование PID, токенов, CRC5 и CRC16"),
            ("scr1_usb_fs_axi.sv", "130", "Верхний модуль AXI Lite и пакетного уровня USB"),
            ("scr1_usb_cdc_regs.h", "60", "Адреса и функции доступа для программы SCR1"),
            ("usb_cdc_axi_tb.sv", "422", "Самопроверяющееся тестовое окружение"),
            ("usb_fs_packet_tb.sv", "351", "Проверка полного байтового пакета USB"),
        ],
        widths=[2.0, 0.65, 3.9],
    )

    axi_heading = add_heading(doc, "Интерфейс AXI Lite")
    axi_heading.paragraph_format.page_break_before = True
    add_body(doc,
        "Ведомый интерфейс имеет 32 разряда адреса и данных. Каналы адреса и данных записи принимаются независимо, поэтому допустимы оба порядка их прихода. Одновременно обслуживается одна операция записи и одна операция чтения. Для корректных адресов возвращается ответ OKAY. Запись в заполненную передающую очередь и чтение из пустой принимающей очереди возвращают SLVERR.")
    add_table(doc,
        ["Адрес", "Имя", "Доступ", "Назначение"],
        [
            ("0x00", "CTRL", "R W", "Бит 0 включает модуль, бит 1 формирует программный сброс"),
            ("0x04", "STATUS", "R", "Состояние конфигурации, адреса, очередей и ответа USB"),
            ("0x08", "IRQ STATUS", "R W1C", "Причины прерывания с очисткой записью единицы"),
            ("0x0C", "IRQ ENABLE", "R W", "Маска разрешённых прерываний"),
            ("0x10", "ADDRESS CFG", "R", "Адрес USB в битах 6 0 и конфигурация в бите 8"),
            ("0x18", "LINE RATE", "R", "Скорость CDC в битах в секунду"),
            ("0x1C", "LINE FORMAT", "R", "Стоповые биты, чётность и число бит данных"),
            ("0x20", "FIFO LEVEL", "R", "Уровни передающей и принимающей очередей"),
            ("0x30", "TX DATA", "W", "Запись одного байта для передачи ведущему USB"),
            ("0x34", "TX LEVEL", "R", "Число байт в передающей очереди"),
            ("0x38", "RX DATA", "R", "Чтение одного принятого байта с удалением из очереди"),
            ("0x3C", "RX LEVEL", "R", "Число байт в принимающей очереди"),
            ("0x40", "CDC CONTROL", "R", "Состояния DTR и RTS"),
            ("0x44", "VERSION", "R", "Версия регистра 0x00010000"),
        ],
        widths=[0.7, 1.35, 0.65, 3.9],
    )

    add_heading(doc, "Прерывания", 2)
    add_table(doc,
        ["Бит", "Событие", "Условие установки"],
        [
            ("0", "RX DATA", "Принят новый пакет EP1"),
            ("1", "TX EMPTY", "Ведущий забрал последний байт передачи"),
            ("2", "RESET", "Получен сброс USB или программный сброс"),
            ("3", "CONFIGURED", "Успешно применён SET CONFIGURATION"),
            ("4", "SETUP", "Получен управляющий запрос EP0"),
        ],
        widths=[0.55, 1.5, 4.55],
    )
    add_body(doc,
        "Выход usb_irq_o является логическим ИЛИ разрешённых и установленных причин. Программа очищает обработанные причины записью единиц в IRQ STATUS.")

    add_heading(doc, "Реализация USB CDC")
    add_body(doc,
        "Контроллер работает как USB 2.0 Full-Speed устройство, то есть устройство полноскоростного режима с максимальным размером пакета 64 байта. Внешний интерфейс принимает поток байтов между признаками начала и окончания пакета. Пакетный автомат проверяет PID, CRC5 токенов и CRC16 данных, извлекает транзакции SETUP, OUT и IN и формирует ответы ACK, DATA, NAK и STALL.")
    ep0_heading = add_heading(doc, "Управляющая конечная точка EP0", 2)
    ep0_heading.paragraph_format.page_break_before = True
    add_table(doc,
        ["Запрос", "Назначение", "Реакция"],
        [
            ("GET DESCRIPTOR", "Получение дескрипторов", "Устройство, конфигурация и три строки"),
            ("SET ADDRESS", "Назначение адреса", "Адрес применяется после стадии состояния"),
            ("SET CONFIGURATION", "Включение конфигурации", "Открывает обмен EP1 и сбрасывает переключатели"),
            ("GET CONFIGURATION", "Чтение конфигурации", "Возвращает один байт"),
            ("SET LINE CODING", "Задание параметров линии CDC", "Сохраняет скорость, стоповые биты, чётность и размер слова"),
            ("GET LINE CODING", "Чтение параметров линии CDC", "Возвращает семь байт"),
            ("SET CONTROL LINE STATE", "Управление DTR и RTS", "Сохраняет два управляющих бита"),
        ],
        widths=[1.65, 2.15, 2.8],
    )
    add_body(doc,
        "Неподдерживаемый управляющий запрос подтверждается на стадии SETUP, после чего EP0 возвращает STALL на стадии данных или состояния. Многопакетный дескриптор конфигурации длиной 67 байт выдаётся пакетами 64 и 3 байта с правильным чередованием DATA1 и DATA0.")

    add_heading(doc, "Конечная точка данных EP1", 2)
    add_body(doc,
        "EP1 реализована как двунаправленная конечная точка Bulk. Записи процессора в TX DATA накапливаются в передающей очереди. По запросу IN ведущий получает до 64 байт. Пакет OUT помещается в принимающую очередь и затем читается процессором через RX DATA.")
    add_body(doc,
        "Если передающая очередь пуста или принимающая очередь не имеет места для полного пакета, устройство отвечает NAK. Повторный OUT с уже обработанным переключателем DATA подтверждается ACK без повторной записи. Это предотвращает дублирование данных после потери подтверждения.")

    add_heading(doc, "Методика верификации")
    add_body(doc,
        "Проверка выполнена Icarus Verilog 12.0 с поддержкой SystemVerilog 2012. Первое тестовое окружение проверяет регистры AXI Lite и внутренние транзакции USB. Второе формирует полные байтовые пакеты с PID и CRC, автоматически сравнивает ответы и завершает моделирование при первом несоответствии. Выходные двоичные файлы создаются во временном каталоге и удаляются после запуска.")
    add_code(doc, "cd D:\\SoC RISC-V\\scr1_usb\\sim\n.\\run_usb_cdc_axi.ps1\n.\\run_usb_fs_packet.ps1")
    add_table(doc,
        ["Область", "Проверенное поведение", "Результат"],
        [
            ("AXI Lite", "Чтение версии, запись управления, независимый порядок каналов AW и W, ответы OKAY", "Пройдено"),
            ("Сброс", "Сброс USB, программный сброс, очистка адреса, конфигурации и очередей", "Пройдено"),
            ("Дескрипторы", "Дескриптор устройства и конфигурация длиной 67 байт двумя пакетами", "Пройдено"),
            ("Адресация", "SET ADDRESS с применением адреса после стадии состояния и игнорирование чужого адреса", "Пройдено"),
            ("CDC", "SET и GET LINE CODING для 115200 8N1, SET CONTROL LINE STATE", "Пройдено"),
            ("Передача IN", "Пять байт HELLO из AXI в пакет EP1 и опустошение очереди", "Пройдено"),
            ("Передача OUT", "Три байта USB из EP1 в AXI и последовательное чтение", "Пройдено"),
            ("Надёжность", "Повторный OUT не дублируется, заполненная очередь вызывает NAK", "Пройдено"),
            ("Пакетный уровень", "PID, CRC5 токенов, CRC16 данных и отбрасывание повреждённого пакета", "Пройдено"),
            ("Ошибки", "Неподдерживаемый запрос вызывает STALL", "Пройдено"),
            ("Прерывания", "Установка пяти причин, маскирование и очистка записью единицы", "Пройдено"),
        ],
        widths=[1.15, 4.75, 0.85],
    )
    add_body(doc,
        "Первый протокол содержит строку PASS: 51 checks completed, второй - PASS: 45 packet-level checks completed. Всего выполнено 96 автоматических проверок. Предупреждения отсутствуют при компиляции обоих USB тестов с ключом Wall.")

    add_heading(doc, "Проверка интеграции с SCR1")
    add_body(doc,
        "В файл axi_top.files добавлены пять RTL файлов USB. В scr1_soc_top число ведомых портов увеличено до четырёх. USB занимает порт 2, а модель ввода вывода перенесена на порт 3. Параметры адреса и байтовый пакетный интерфейс USB добавлены в верхний модуль и тестовое окружение SCR1. Для штатного теста входы модели ведущего USB зафиксированы в неактивном состоянии.")
    add_body(doc,
        "Верхний модуль scr1_soc_top успешно прошёл отдельную синтаксическую компиляцию Icarus Verilog с USB исходниками. Полная компиляция всего SCR1 этим симулятором невозможна из-за неподдерживаемых конструкций утверждений SystemVerilog и распакованных структур в исходном SCR1. Это ограничение Icarus, а не ошибка USB модуля. Штатная полная система должна проверяться Verilator, для которого исходный проект уже содержит сценарии сборки.")

    add_heading(doc, "Ограничения текущей версии")
    add_bullet(doc, "Нет электрического уровня USB D+ и D-, последовательностей SYNC и EOP, кодирования NRZI и вставки битов. PID, CRC5 и CRC16 реализованы на пакетном уровне.")
    add_bullet(doc, "USB и AXI Lite используют одну тактовую частоту. Для аппаратной реализации с отдельной частотой PHY нужны асинхронные очереди и синхронизаторы.")
    add_bullet(doc, "Внутренний транзакционный интерфейс имеет поле данных 512 бит. Внешняя граница верхнего модуля уже использует потоковый байтовый интерфейс, подходящий для модели UTMI.")
    add_bullet(doc, "Реализован один вариант конфигурации CDC ACM. Управление несколькими конфигурациями, удалённое пробуждение и приостановка шины не реализованы.")
    add_bullet(doc, "Проверена логика USB контроллера и его структура подключения к SCR1. Выполнение программы самим ядром SCR1 через полную модель требует установленного Verilator и компилятора RISC V.")

    add_heading(doc, "Следующий этап")
    add_body(doc,
        "Следующая версия должна добавить модель физического уровня между байтовым пакетным интерфейсом и сигналами D+ и D-. Она должна формировать SYNC и EOP, выполнять NRZI, вставку и удаление битов и моделировать сброс шины по состоянию линий. Пакетный уровень с PID и CRC уже реализован и проверен.")
    add_body(doc,
        "После установки Verilator и набора средств компиляции RISC V следует добавить короткую программу SCR1. Она должна включить USB, записать строку в TX DATA, дождаться приёма пакета, прочитать RX DATA и записать признак успешного завершения в контрольный регистр тестового окружения. Такой тест закроет путь процессор AXI Lite USB ведущий и обратно.")

    add_heading(doc, "Итог")
    add_body(doc,
        "Разработана проверенная версия USB CDC IP модуля для SCR1. Программный интерфейс, очереди, прерывания, EP0, EP1 и пакетный уровень с PID и CRC работают в моделировании. Модуль структурно подключён к существующему коммутатору AXI Lite по адресу 0x40002000. Все 96 автоматических проверок пройдены. Для перехода к электрическим сигналам шины USB остаётся добавить физический уровень NRZI и D+ D-.")

    doc.save(OUT)
    print(OUT)


if __name__ == "__main__":
    build_report()

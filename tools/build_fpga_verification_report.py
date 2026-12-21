from pathlib import Path

from PIL import Image, ImageDraw
from docx import Document
from docx.enum.text import WD_ALIGN_PARAGRAPH
from docx.oxml import OxmlElement
from docx.oxml.ns import qn
from docx.opc.constants import RELATIONSHIP_TYPE as RT
from docx.shared import Inches, Pt

from build_usb_report import (
    add_body,
    add_bullet,
    add_code,
    add_heading,
    add_page_number,
    add_table,
    configure_styles,
    load_font,
    set_run_font,
    style_paragraph,
)


ROOT = Path(__file__).resolve().parents[2]
PROJECT = ROOT / "scr1_usb"
OUT = ROOT / "Отчет_аппаратная_верификация_USB_SCR1_ZynqMini.docx"
ASSET_DIR = PROJECT / "docs" / "report_assets"
STAND_PNG = ASSET_DIR / "usb_scr1_zynqmini_stand.png"

NAVY = (23, 54, 93)
BLUE = (220, 230, 241)
PALE = (237, 243, 248)
GRAY = (90, 90, 90)


def draw_centered(draw, box, text, font, fill=(20, 20, 20)):
    left, top, right, bottom = box
    bbox = draw.multiline_textbbox((0, 0), text, font=font, spacing=7, align="center")
    width = bbox[2] - bbox[0]
    height = bbox[3] - bbox[1]
    draw.multiline_text(
        ((left + right - width) / 2, (top + bottom - height) / 2),
        text,
        font=font,
        fill=fill,
        spacing=7,
        align="center",
    )


def make_stand_image():
    ASSET_DIR.mkdir(parents=True, exist_ok=True)
    image = Image.new("RGB", (1900, 980), "white")
    draw = ImageDraw.Draw(image)
    title_font = load_font(44, True)
    box_font = load_font(29, True)
    text_font = load_font(25, False)
    small_font = load_font(21, False)

    draw.text((75, 45), "Стенд аппаратной верификации", font=title_font, fill=(0, 0, 0))

    boxes = [
        ((70, 250, 360, 440), "Персональный\nкомпьютер\nUSB host", BLUE),
        ((455, 250, 755, 440), "Внешний\nULPI PHY\nUSB device", PALE),
        ((855, 175, 1780, 690), "Плата Zynq Mini с XC7Z020", (248, 248, 248)),
        ((930, 275, 1210, 465), "Адаптер\nULPI в поток\nбайтов", PALE),
        ((1305, 275, 1595, 465), "USB CDC IP\nEP0 EP1\nFIFO", BLUE),
        ((1305, 535, 1595, 700), "AXI Lite\n0x40002000", PALE),
        ((930, 535, 1210, 700), "Ядро SCR1\nтестовая\nпрограмма", BLUE),
    ]
    for box, label, color in boxes:
        draw.rounded_rectangle(box, radius=22, fill=color, outline=NAVY, width=4)
        if label.startswith("Плата"):
            draw_centered(draw, (900, 185, 1735, 260), label, text_font)
        else:
            draw_centered(draw, box, label, box_font)

    def arrow(start, end, both=False):
        draw.line([start, end], fill=NAVY, width=7)
        ex, ey = end
        sx, sy = start
        if abs(ex - sx) >= abs(ey - sy):
            sign = 1 if ex > sx else -1
            draw.polygon([(ex, ey), (ex - 24 * sign, ey - 14), (ex - 24 * sign, ey + 14)], fill=NAVY)
            if both:
                draw.polygon([(sx, sy), (sx + 24 * sign, sy - 14), (sx + 24 * sign, sy + 14)], fill=NAVY)
        else:
            sign = 1 if ey > sy else -1
            draw.polygon([(ex, ey), (ex - 14, ey - 24 * sign), (ex + 14, ey - 24 * sign)], fill=NAVY)

    arrow((360, 345), (455, 345), both=True)
    arrow((755, 345), (930, 345), both=True)
    arrow((1210, 370), (1305, 370), both=True)
    arrow((1450, 465), (1450, 535), both=True)
    arrow((1305, 620), (1210, 620), both=True)

    draw.text((365, 285), "D+ D-", font=small_font, fill=GRAY)
    draw.text((760, 285), "ULPI 60 МГц", font=small_font, fill=GRAY)
    draw.text((1215, 310), "пакеты USB", font=small_font, fill=GRAY)
    draw.text((1180, 735), "Отладка и журнал через отдельный UART", font=text_font, fill=GRAY)
    draw.text((80, 790), "Важно: встроенный USB Host платы подключен к процессорной системе Zynq и не заменяет\nвнешний физический интерфейс для пользовательского USB устройства в программируемой логике.", font=text_font, fill=(40, 40, 40), spacing=8)
    image.save(STAND_PNG)


def add_hyperlink(paragraph, text, url):
    part = paragraph.part
    rel_id = part.relate_to(url, RT.HYPERLINK, is_external=True)
    hyperlink = OxmlElement("w:hyperlink")
    hyperlink.set(qn("r:id"), rel_id)
    run = OxmlElement("w:r")
    run_properties = OxmlElement("w:rPr")
    color = OxmlElement("w:color")
    color.set(qn("w:val"), "17365D")
    underline = OxmlElement("w:u")
    underline.set(qn("w:val"), "single")
    run_properties.extend([color, underline])
    run.append(run_properties)
    text_node = OxmlElement("w:t")
    text_node.text = text
    run.append(text_node)
    hyperlink.append(run)
    paragraph._p.append(hyperlink)


def add_source(doc, label, url):
    p = doc.add_paragraph()
    style_paragraph(p, 1.1, 0, 5)
    r = p.add_run(label + " ")
    set_run_font(r)
    add_hyperlink(p, url, url)


def add_status_paragraph(doc):
    p = doc.add_paragraph()
    style_paragraph(p, 1.15, 0, 9)
    r = p.add_run("Статус документа  ")
    set_run_font(r, bold=True)
    r = p.add_run(
        "проект отчета для воспроизводимой аппаратной проверки. Реальные измерения на плате "
        "и подключение к физической линии USB не выполнялись. Фактические результаты "
        "моделирования приведены отдельно от критериев будущего стендового испытания."
    )
    set_run_font(r)


def build_report():
    make_stand_image()
    doc = Document()
    configure_styles(doc)
    section = doc.sections[0]
    section.page_width = Inches(8.27)
    section.page_height = Inches(11.69)
    section.top_margin = Inches(0.72)
    section.bottom_margin = Inches(0.68)
    section.left_margin = Inches(0.8)
    section.right_margin = Inches(0.8)
    add_page_number(section.footer.paragraphs[0])

    doc.core_properties.title = "Аппаратная верификация USB модуля с SCR1 на плате Zynq Mini"
    doc.core_properties.subject = "Проект отчета для платы XC7Z020"
    doc.core_properties.author = "Команда проекта SCR1"

    p = doc.add_paragraph(style="Title")
    p.alignment = WD_ALIGN_PARAGRAPH.CENTER
    p.paragraph_format.space_before = Pt(78)
    p.paragraph_format.space_after = Pt(22)
    r = p.add_run("Аппаратная верификация USB модуля с ядром SCR1 на плате Zynq Mini")
    set_run_font(r, "Aptos Display", 25, True)

    p = doc.add_paragraph()
    p.alignment = WD_ALIGN_PARAGRAPH.CENTER
    style_paragraph(p, 1.2, 0, 12)
    r = p.add_run("Проект отчета для стенда на XC7Z020")
    set_run_font(r, size=14)

    p = doc.add_paragraph()
    p.alignment = WD_ALIGN_PARAGRAPH.CENTER
    p.paragraph_format.space_before = Pt(140)
    r = p.add_run("USB 2.0 Full Speed CDC ACM\nAXI Lite\n11 ноября 2026 года")
    set_run_font(r, size=12)

    doc.add_page_break()

    add_heading(doc, "Назначение и вывод")
    add_status_paragraph(doc)
    add_body(
        doc,
        "Разработанный контроллер USB CDC связан с ядром SCR1 через AXI Lite и прошел 96 автоматических проверок в моделировании. Для аппаратной проверки на плате Zynq Mini недостаточно перенести только существующий верхний модуль: текущая граница USB принимает и выдает байты пакетов, а не электрические сигналы D+ и D-. Между контроллером и разъемом нужен физический приемопередатчик ULPI или UTMI и адаптер к потоковому интерфейсу модуля.",
    )
    add_body(
        doc,
        "Плата из указанной статьи построена на XC7Z020 CLG400, содержит 512 Мбайт DDR3 и разъем USB Host. Этот разъем обслуживается процессорной системой Zynq. Поэтому он не является прямым физическим интерфейсом для пользовательского USB устройства, реализованного рядом с SCR1 в программируемой логике. Практический стенд должен использовать внешний ULPI приемопередатчик, подключенный к выводам PL, либо отдельную плату расширения с собственным разъемом USB Device.",
    )

    add_heading(doc, "Исходные данные")
    add_table(
        doc,
        ["Объект", "Принятая конфигурация"],
        [
            ("Плата", "Zynq Mini с кристаллом XC7Z020 CLG400"),
            ("Память платы", "DDR3 SDRAM 512 Мбайт MT41J256M16"),
            ("Тактовый генератор PL", "50 МГц по описанию платы"),
            ("Процессор в PL", "SCR1 с ведущим интерфейсом AXI4 и преобразованием в AXI Lite"),
            ("USB контроллер", "USB 2.0 Full Speed CDC ACM с EP0 и двунаправленной EP1"),
            ("Адрес USB", "0x40002000, область 256 байт"),
            ("Буферы", "Передающий и приемный FIFO по 128 байт"),
            ("Прерывание", "Линия 2 контроллера IPIC SCR1"),
        ],
        widths=[1.75, 4.65],
    )

    add_heading(doc, "Стенд аппаратной верификации")
    p = doc.add_paragraph()
    p.alignment = WD_ALIGN_PARAGRAPH.CENTER
    p.paragraph_format.keep_with_next = True
    p.add_run().add_picture(str(STAND_PNG), width=Inches(6.45))
    cap = doc.add_paragraph()
    cap.alignment = WD_ALIGN_PARAGRAPH.CENTER
    style_paragraph(cap, 1.0, 2, 10)
    r = cap.add_run("Рисунок 1  Предлагаемая структура стенда")
    set_run_font(r, size=9.5)

    add_body(
        doc,
        "Компьютер выполняет роль ведущего USB и открывает созданный виртуальный последовательный порт. Внешний ULPI приемопередатчик преобразует D+ и D- в восьмиразрядный поток с тактовой частотой 60 МГц. Адаптер в PL добавляет и удаляет SYNC и EOP, выполняет NRZI, вставку битов и преобразование ULPI в байтовые границы существующего пакетного автомата.",
    )

    add_heading(doc, "Необходимые доработки проекта")
    add_bullet(doc, "Добавить внешний приемопередатчик ULPI с разъемом USB Device и согласовать напряжение его выводов с выбранным банком ввода вывода XC7Z020.")
    add_bullet(doc, "Реализовать адаптер ULPI к сигналам usb_rx_active, usb_rx_valid, usb_rx_data, usb_tx_valid, usb_tx_data и usb_tx_ready.")
    add_bullet(doc, "Разделить домены тактирования 60 МГц ULPI и системной частоты SCR1 с помощью асинхронных FIFO и двухтактных синхронизаторов для одиночных признаков.")
    add_bullet(doc, "Сформировать сброс USB по состоянию линии и передать его на вход usb_bus_reset_i.")
    add_bullet(doc, "Добавить ограничения выводов и временные ограничения XDC по схеме конкретной платы и модуля ULPI.")
    add_bullet(doc, "Исключить одновременное использование встроенного USB Host платы и внешнего USB Device в одном разъеме или через пассивное соединение.")

    add_heading(doc, "Программа для SCR1")
    add_body(
        doc,
        "Тестовая программа должна проверить доступность регистров, включить контроллер, разрешить прерывания приема и передачи, отправить строку SCR1 USB READY и перейти в режим эха. Каждый принятый байт читается из RX DATA и записывается в TX DATA. Счетчики принятых и переданных байтов сохраняются в памяти и периодически выводятся через отдельный UART отладки.",
    )
    code_paragraph = add_code(
        doc,
        "USB_CTRL = 0x00000001\n"
        "USB_IRQ_ENABLE = RX_NOT_EMPTY | TX_SPACE | BUS_RESET\n"
        "передать(\"SCR1 USB READY\\r\\n\")\n"
        "пока истина\n"
        "    если USB_RX_LEVEL != 0  передать(прочитать USB_RX_DATA)",
    )
    code_paragraph.paragraph_format.keep_together = True

    add_heading(doc, "Последовательность проверки")
    add_table(
        doc,
        ["Этап", "Действия", "Критерий успешного завершения"],
        [
            ("1", "Синтезировать SCR1, коммутатор AXI Lite, USB IP и адаптер ULPI", "Нет критических предупреждений; выполнены временные ограничения"),
            ("2", "Запрограммировать PL и снять SCR1 со сброса", "Через UART видна версия USB 0x00010000"),
            ("3", "Подключить внешний разъем USB Device к компьютеру", "В журнале ведущего появляется новое устройство"),
            ("4", "Проверить GET DESCRIPTOR, SET ADDRESS и SET CONFIGURATION", "Устройство переходит в состояние configured"),
            ("5", "Открыть виртуальный последовательный порт", "Получена строка SCR1 USB READY"),
            ("6", "Передать наборы 1, 64, 127, 128 и 1024 байта", "Эхо совпадает побайтно, потерь и перестановок нет"),
            ("7", "Заполнить приемный FIFO паузой программы", "Контроллер отвечает NAK и продолжает после освобождения FIFO"),
            ("8", "Выполнить повторное подключение и сброс шины", "Адрес и конфигурация сброшены, повторное перечисление успешно"),
            ("9", "Передавать псевдослучайный поток не менее 30 минут", "Ошибки данных, зависания и неожиданные STALL отсутствуют"),
        ],
        widths=[0.48, 3.0, 2.95],
    )

    add_heading(doc, "Подтвержденные результаты моделирования")
    add_table(
        doc,
        ["Набор проверок", "Проверено", "Результат"],
        [
            ("AXI и CDC", "Регистры AXI Lite, FIFO, прерывания, EP0, дескрипторы, адресация, EP1, NAK и STALL", "51 из 51"),
            ("Пакетный уровень", "PID, CRC5, CRC16, DATA0 и DATA1, поврежденные пакеты, неверный адрес и повтор OUT", "45 из 45"),
            ("Итого", "Два автоматических тестовых окружения Icarus Verilog", "96 из 96"),
        ],
        widths=[1.35, 4.2, 0.9],
    )
    add_body(
        doc,
        "Повторный запуск 11 ноября 2026 года завершился строками PASS 51 checks completed и PASS 45 packet level checks completed. Эти результаты подтверждают цифровую логику до байтовой границы физического уровня. Они не подтверждают целостность сигнала D+ и D-, работу ULPI, назначение выводов или выполнение временных ограничений на конкретной плате.",
    )

    add_heading(doc, "Форма протокола аппаратных результатов")
    add_table(
        doc,
        ["Проверка", "Фактическое значение", "Состояние"],
        [
            ("Отчет Vivado об использовании ресурсов", "Заполняется после синтеза", "Не измерено"),
            ("Худший временной запас", "Заполняется после реализации", "Не измерено"),
            ("Перечисление в Windows или Linux", "Идентификаторы и журнал ведущего", "Не проверено"),
            ("Передача SCR1 в компьютер", "Число байтов и контрольная сумма", "Не проверено"),
            ("Передача компьютера в SCR1", "Число байтов и контрольная сумма", "Не проверено"),
            ("Непрерывный обмен 30 минут", "Ошибки и повторные подключения", "Не проверено"),
            ("Сброс и повторное перечисление", "Время восстановления", "Не проверено"),
        ],
        widths=[2.35, 3.1, 1.0],
    )

    add_heading(doc, "Риски и меры контроля")
    add_table(
        doc,
        ["Риск", "Последствие", "Мера контроля"],
        [
            ("Несовместимое напряжение ULPI и банка PL", "Повреждение платы или нестабильные уровни", "Проверить схему, VCCO и паспорт PHY до подключения"),
            ("Нет перехода между доменами 60 МГц и системным тактом", "Потеря байтов и метастабильность", "Асинхронные FIFO, синхронизаторы и отдельная проверка перехода"),
            ("Неверные выводы XDC", "Отсутствие обмена или конфликт линий", "Сверка со схемой и проверка I/O Planning перед прошивкой"),
            ("Использование порта USB Host как USB Device", "Конфликт VBUS и отсутствие перечисления", "Отдельный разъем Device на внешнем PHY"),
            ("Недостаточная обработка сброса USB", "Старый адрес после переподключения", "Проверка сброса длительностью не менее 10 мс и повторного перечисления"),
        ],
        widths=[2.05, 2.2, 2.2],
    )

    add_heading(doc, "Критерий завершения аппаратной верификации")
    add_body(
        doc,
        "Аппаратная верификация считается завершенной после выполнения временных ограничений, устойчивого перечисления CDC ACM, двунаправленного обмена без ошибок для всех тестовых размеров, корректного NAK при заполненном FIFO, успешного восстановления после сброса и непрерывной работы не менее 30 минут. К отчету должны быть приложены отчеты Vivado, журнал ведущего USB, контрольные суммы потоков и версия прошивки SCR1.",
    )

    add_heading(doc, "Итог")
    add_body(
        doc,
        "Существующий USB IP модуль и подключение к SCR1 готовы к переносу на XC7Z020 на уровне цифровой логики и AXI Lite. Прямое испытание через встроенный USB Host платы некорректно, поскольку он относится к процессорной системе Zynq. Реалистичный стенд использует внешний ULPI PHY на выводах PL, адаптер физического уровня и переход между тактовыми доменами. До сборки такого стенда подтвержденным результатом остаются 96 из 96 проверок моделирования; аппаратные показатели должны быть внесены в подготовленную форму протокола после реального запуска.",
    )

    sources_heading = add_heading(doc, "Источники")
    sources_heading.paragraph_format.page_break_before = True
    add_source(doc, "Статья о создании собственного AXI IP на Zynq Mini", "https://habr.com/ru/companies/timeweb/articles/725022/")
    add_source(doc, "Обзор платы Zynq Mini с XC7Z020", "https://habr.com/ru/articles/721146/")
    add_source(doc, "Техническое руководство AMD Zynq 7000 UG585", "https://docs.amd.com/r/en-US/ug585-zynq-7000-SoC-TRM/Introduction")
    add_source(doc, "Описание USB контроллеров и ULPI в Zynq 7000", "https://docs.amd.com/r/en-US/ug585-zynq-7000-SoC-TRM/USB-Controllers-Each-as-Host-Device-or-OTG-Two")

    doc.save(OUT)
    print(OUT)


if __name__ == "__main__":
    build_report()

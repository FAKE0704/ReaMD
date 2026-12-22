import SwiftUI
import SwiftMath
import UIKit

/// 数学公式的排版，用的是 SwiftMath（iosMath 的 Swift 移植）。解析在 `MarkReaderCore` 里做，这里只管把 LaTeX 排成图。
/// 界面那边只认这一个类型。
///
/// 公式都是用 SwiftMath 的 `MTMathImage` 排版、出图：行内的嵌在文字里，基线对着文字的基线（`InlineText.text`）；
/// 独占一行的放在 `MathBlockView` 里。这样碰 SwiftMath 的调用都发生在这一把锁里（见 `lock`）。
enum MathRenderer {
    /// 数学字体的字号比正文放大这么多：Latin Modern 的 x 高度比系统字体矮，不放大的话公式看着比正文小一圈。
    /// Obsidian 里的 MathJax 也是对齐 x 高度的。
    static let scale: CGFloat = 1.21

    /// SwiftMath 没说能不能几个线程一起用，字体管理器又是共享的：对它的调用都排在这一把锁上。
    /// 解析时在后台线程上问 `supports`，同时主线程可能正在给屏幕上的公式出图。
    /// 递归锁：出图的时候里面还会调 `list`。
    static let lock = NSRecursiveLock()

    /// 行内公式里的分式和上下限按 TeX、KaTeX 的规矩排：分子分母小一号，`\sum`、`\lim` 的下标放在侧面。Obsidian 里的 MathJax 也是这样。
    /// 引擎默认的另一套（`readable`）在行内也把分子分母排成原尺寸、下标放在正上方正下方，一行文字被撑得很高。
    /// 这是引擎的全局设置，排过一次以后不能再换，所以放在静态量里，第一次出图以前定下来（`image` 一开头用到它）。
    private static let conventions: Void = { MTLayoutConventions.current = .tex }()

    /// 解析好的公式，按 LaTeX 存
    private static var lists: [String: MTMathList] = [:]
    /// 排好的公式，按 LaTeX、字号、颜色、行内还是独占一行存：SwiftUI 每重排一块都重新要一遍图
    private static let images: NSCache<NSString, TypesetFormula> = {
        let cache = NSCache<NSString, TypesetFormula>()
        cache.totalCostLimit = 32 << 20
        return cache
    }()

    /// 这条 LaTeX 画不画得出来
    static func supports(_ latex: String) -> Bool {
        list(latex) != nil
    }

    /// 画不画得出来；画不出来时给出报错的信息。数覆盖率用（`MathCoverage`），读的时候只问 `supports`。
    static func failure(of latex: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        var error: NSError?
        guard MTMathListBuilder.build(fromString: compatible(latex), error: &error) != nil, error == nil else {
            return error?.localizedDescription ?? "?"
        }
        return nil
    }

    /// Obsidian 的 MathJax 认、SwiftMath 不认的写法，换成等价的写法再交给它。左边是正则，右边是替换成的样子。
    ///
    /// 12-20 在创始人的库上量的：3674 个公式里 37 个画不出来，大半是这几条，换过以后剩 11 个。
    /// `\sub` 不是标准命令、猜不出本意，没往里加。
    private static let compatibilities: [(pattern: String, template: String)] = [
        // 行尾落单的反斜杠：想写的是换行 `\\`，导出的时候少了一个
        ("(?<!\\\\)\\\\(?!\\\\)(?=\\s*\\n)", "\\\\\\\\"),
        ("\\\\S(?![a-zA-Z])", "§"),
        ("\\\\rightsquigarrow(?![a-zA-Z])", "⇝"),
        ("\\\\triangleleft(?![a-zA-Z])", "◁"),
        ("\\\\textrm(?![a-zA-Z])", "\\\\mathrm"),
        // 字母头上的 caron
        ("\\\\v(?![a-zA-Z])", "\\\\check"),
        // 不是标准命令，可意思只有一个
        ("\\\\exist(?![a-zA-Z])", "\\\\exists"),
    ]

    static func compatible(_ latex: String) -> String {
        var text = longEquals(in: latex)
        for rule in compatibilities {
            text = text.replacingOccurrences(of: rule.pattern, with: rule.template, options: .regularExpression)
        }
        return text
    }

    /// `\xlongequal{X}`（长等号，上面带字）换成 `\overset{X}{=}`。花括号里还可以套花括号，正则数不清括号，手工找配对。
    private static func longEquals(in latex: String) -> String {
        let command = "\\xlongequal"
        var out = ""
        var cursor = latex.startIndex
        while let range = latex.range(of: command, range: cursor..<latex.endIndex) {
            let after = latex[range.upperBound...].drop(while: { $0 == " " || $0 == "\t" })
            // 后面紧跟字母的是别的命令；括号不配对的照原样留着
            guard let first = after.first, !first.isLetter, first == "{",
                  let close = closingBrace(in: after) else {
                out += latex[cursor..<range.upperBound]
                cursor = range.upperBound
                continue
            }
            out += latex[cursor..<range.lowerBound]
            out += "\\overset{" + after[after.index(after: after.startIndex)..<close] + "}{=}"
            cursor = after.index(after: close)
        }
        out += latex[cursor...]
        return out
    }

    /// `text` 以 `{` 开头，返回和它配对的 `}` 的下标；配不上返回 `nil`
    private static func closingBrace(in text: Substring) -> String.Index? {
        var depth = 0
        var index = text.startIndex
        while index < text.endIndex {
            if text[index] == "{" { depth += 1 }
            if text[index] == "}" {
                depth -= 1
                if depth == 0 { return index }
            }
            index = text.index(after: index)
        }
        return nil
    }

    /// 解析 LaTeX，画不出来的返回 `nil`
    static func list(_ latex: String) -> MTMathList? {
        lock.lock()
        defer { lock.unlock() }
        if let list = lists[latex] { return list }
        var error: NSError?
        guard let list = MTMathListBuilder.build(fromString: compatible(latex), error: &error), error == nil else { return nil }
        if lists.count > 2000 { lists.removeAll(keepingCapacity: true) }
        lists[latex] = list
        return list
    }

    /// 行内公式排成的一张图，和它的基线离图的下沿多高（`TypesetFormula.baseline`）。
    ///
    /// `Text` 把图的下沿贴着文字的基线放（12-20 在 iOS 26.5 的模拟器上量过，差不过 1 个像素），公式的基线却在离图的下沿
    /// `baseline` 的地方。照这么放，整个公式比文字高出 `baseline`：括号、上下标都往上飘，行里头重脚轻（创始人 12-21 在真机上指出来的）。
    /// 所以嵌进文字的时候把图往下挪 `baseline`（`InlineText.text`），公式的基线和文字的基线重合，上下才居中。
    static func inline(_ latex: String, fontSize: CGFloat, color: UIColor) -> TypesetFormula? {
        image(latex, fontSize: fontSize * scale, color: color, display: false)
    }

    /// 独占一行的公式：短的居中，比栏宽就左右滚。`fontSize` 是正文的字号。
    static func block(_ latex: String, fontSize: CGFloat, color: UIColor) -> some View {
        MathBlockView(latex: latex, image: image(latex, fontSize: fontSize * scale, color: color, display: true)?.image)
            .padding(.vertical, fontSize * 0.15)
    }

    /// 排版、出图。`fontSize` 是数学字体的字号。画不出来返回 `nil`。
    private static func image(_ latex: String, fontSize: CGFloat, color: UIColor, display: Bool) -> TypesetFormula? {
        _ = conventions
        // 键里写解开的颜色，不写 UIColor 的描述。动态颜色（经典主题的正文色 `.primary`）的描述里只有对象的地址：
        // 界面上每回都新造一个颜色，命不命中看内存分配器把地址给不给回同一个（12-20 在创始人的库上连着要两遍量的是 84%），
        // 先后的两个颜色占了同一个地址，还会拿回按另一个颜色画的图。动态颜色按此刻的外观解，和下面出图时解出来的是同一个。
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        let components = color.getRed(&red, green: &green, blue: &blue, alpha: &alpha) ? "\(red) \(green) \(blue) \(alpha)" : "\(color)"
        let key = "\(display)|\(fontSize)|\(components)|\(latex)" as NSString
        if let typeset = images.object(forKey: key) { return typeset }
        lock.lock()
        defer { lock.unlock() }
        if let typeset = images.object(forKey: key) { return typeset }   // 排队等锁的时候别的块可能刚出过同一张
        guard list(latex) != nil else { return nil }                      // 画不出来的不走到出图这一步

        let font = MTFontManager.manager.latinModernFont(withSize: fontSize)
        // 数学字体里没有汉字这些，`\text{损失函数}` 另找系统字体
        font?.fallbackFont = UIFont.systemFont(ofSize: fontSize) as CTFont
        // `MTMathImage` 排版、出图：排版结果用的是 y 往上的坐标，它出图前会把坐标系翻过来。
        // 别拿 label 往图层里画，那条路不翻坐标系，出来的是上下颠倒的（12-20 试过）。
        let math = MTMathImage(latex: compatible(latex), fontSize: fontSize, textColor: color,
                               labelMode: display ? .display : .text, textAlignment: .center)
        math.font = font
        // 左右各留一点，斜体的字头不出血
        math.contentInsets = UIEdgeInsets(top: 0, left: 1, bottom: 0, right: 1)
        guard let image = math.asImage().1, image.size.width > 0, image.size.height > 0 else { return nil }
        // 独占一行的公式整张图居中放，用不上基线
        let typeset = TypesetFormula(image: image, baseline: display ? 0 : baseline(of: math, in: image))
        images.setObject(typeset, forKey: key, cost: typeset.cost)
        return typeset
    }

    /// 公式的基线离图的下沿多高。
    ///
    /// 排版的结果（`MTMathListDisplay`，知道上下各伸多长）只有 SwiftMath 的标签视图拿得到，出图的 `MTMathImage` 不给，
    /// 排版的入口本身没公开。所以另排一遍：同一个公式、同一个字体、同一种模式，排出来的一样。
    /// 基线不是简单等于下伸：公式不到半个字号高时，出图按半个字号居中放，基线会落到图的下面一点（见 `MTMathImage.asImage`），
    /// 这种公式本来就看不出偏，不挪。
    private static func baseline(of math: MTMathImage, in image: UIImage) -> CGFloat {
        let label = MTMathUILabel()
        label.font = math.font
        label.labelMode = math.labelMode
        label.latex = math.latex
        label.setNeedsLayout()
        label.layoutIfNeeded()
        guard let display = label.displayList else { return 0 }
        let content = max(display.ascent + display.descent, math.fontSize / 2)
        return max(0, (image.size.height - content) / 2 + display.descent)
    }
}

/// 排好的一个公式：一张图，和公式的基线离图的下沿多高（下沿到基线那一段是留给下标的）。
/// 引用类型：缓存里存的是它，同一个公式紧接着再要一遍拿到的还是这一个（`MathCoverage` 靠这个数缓存的命中）。
final class TypesetFormula {
    let image: UIImage
    let baseline: CGFloat

    fileprivate init(image: UIImage, baseline: CGFloat) {
        self.image = image
        self.baseline = baseline
    }

    /// 这张图占的字节
    var cost: Int { Int(image.size.width * image.size.height * image.scale * image.scale * 4) }
}

/// 独占一行的公式。宽度跟着给的走（至少占满栏宽，公式才居中），高度是公式的高。
/// 界面测试靠 `math-block` 这个标识找到它，读出来是它的 LaTeX（公式本身是图，读屏软件也靠这个）。
struct MathBlockView: UIViewRepresentable {
    let latex: String
    /// 排好的公式；画不出来是 `nil`，那时照原文显示
    let image: UIImage?

    func makeUIView(context: Context) -> MathScrollView {
        MathScrollView()
    }

    func updateUIView(_ view: MathScrollView, context: Context) {
        view.show(latex: latex, image: image)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: MathScrollView, context: Context) -> CGSize? {
        // 高度取 `show` 里定下的，宽度的提议是有限数（栏宽）就用它，公式才居中
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? uiView.contentSize.width
        return CGSize(width: width, height: uiView.contentSize.height)
    }
}

/// 一个能左右滚的视图，里面装着公式的一张图。图按公式自己的宽度排成一行：比视图窄时居中，比视图宽时左右滚。
/// 画不出公式时里面是一段照原文显示的文字。
final class MathScrollView: UIScrollView {
    private let label = UILabel()
    private var shown: (latex: String, image: UIImage?)?

    init() {
        super.init(frame: .zero)
        showsHorizontalScrollIndicator = false
        label.isAccessibilityElement = true
        label.accessibilityIdentifier = "math-block"
        label.accessibilityTraits = .staticText
        label.numberOfLines = 0
        addSubview(label)
    }

    required init?(coder: NSCoder) { nil }

    func show(latex: String, image: UIImage?) {
        if let shown, shown.latex == latex, shown.image === image { return }
        shown = (latex, image)
        label.accessibilityLabel = latex
        label.font = nil
        if let image {
            label.text = nil
            label.attributedText = NSAttributedString(attachment: NSTextAttachment(image: image))
        } else {
            label.text = "$$\(latex)$$"
            label.font = UIFont.monospacedSystemFont(ofSize: 15, weight: .regular)
        }
        // 高低在这儿就定下来：SwiftUI 问尺寸可能在这个视图排布之前，那时再量就是 0，整块都不显示（12-20 试过）
        let size = label.intrinsicContentSize
        contentSize = CGSize(width: max(bounds.width, size.width), height: size.height)
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = label.intrinsicContentSize
        label.frame = CGRect(x: max(0, (bounds.width - size.width) / 2), y: 0, width: size.width, height: size.height)
        contentSize = CGSize(width: max(bounds.width, size.width), height: size.height)
    }
}

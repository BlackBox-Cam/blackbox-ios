import SwiftUI

/// The BlackBox logo in its 867×816 drawing space, taken from the design's vector file:
/// the box mark, then the BLACKBOX wordmark one outline at a time, in the order the loading
/// screen draws them. The counters of B, A and O are outlines of their own, so the paths
/// are filled even-odd.
nonisolated enum BlackBoxLogoOutlines {
    static let canvasSize = CGSize(width: 867, height: 816)

    /// The box mark, filled from the first frame.
    static let markPath = path(markOutlines)

    /// The whole wordmark, for the fill.
    static let wordmarkPath = path(wordmarkOutlines)

    /// Each wordmark outline on its own, for drawing the strokes one after another.
    static let wordmarkOutlinePaths = wordmarkOutlines.map { path([$0]) }

    /// Polygons as `M x,y L x,y … Z`, the form the design file uses.
    private static let markOutlines = [
        "M718,380 L712,375 L707,373 L696,373 L690,375 L457,494 L450,507 L450,639 L703,509 L712,500 L721,484 L724,476 L727,457 L726,402 L724,392Z",
        "M719,203 L713,197 L707,194 L700,193 L691,195 L461,311 L454,318 L450,328 L450,458 L701,331 L707,326 L713,319 L721,305 L726,285 L726,223 L724,214Z",
        "M135,168 L135,470 L138,482 L143,493 L147,499 L157,509 L318,600 L320,600 L343,614 L394,641 L406,645 L406,327 L401,312 L396,305 L390,300 L372,292 L353,281 L351,281 L169,186 L137,168Z",
        "M161,129 L163,135 L168,140 L408,261 L426,266 L442,265 L455,261 L579,197 L593,191 L626,173 L646,164 L679,146 L693,140 L700,134 L700,131 L694,125 L672,114 L636,98 L634,96 L497,31 L449,7 L434,3 L417,3 L400,8 L168,120 L163,124Z"
    ]

    private static let wordmarkOutlines = [
        "M786,731 L814,770 L786,807 L785,810 L801,810 L822,782 L826,784 L845,810 L862,810 L833,771 L833,768 L861,731 L844,731 L824,757 L821,756 L803,731Z",
        "M564,731 L564,809 L565,810 L614,810 L625,806 L632,798 L634,791 L634,784 L632,778 L621,768 L627,763 L630,757 L630,747 L627,740 L622,735 L613,731Z",
        "M578,777 L580,775 L610,775 L618,781 L619,790 L615,795 L611,797 L580,797 L578,795Z",
        "M578,745 L580,743 L608,743 L614,747 L616,751 L615,758 L610,763 L607,764 L580,764 L578,762Z",
        "M449,731 L448,732 L449,733 L449,756 L448,757 L449,810 L463,810 L463,789 L477,775 L482,779 L506,810 L523,810 L524,809 L488,765 L521,731 L502,731 L465,768 L463,767 L463,731Z",
        "M254,731 L213,810 L228,810 L238,793 L278,793 L287,810 L302,810 L264,732Z",
        "M257,753 L260,755 L271,778 L269,781 L268,780 L246,781 L244,779Z",
        "M117,731 L116,732 L117,736 L116,742 L116,758 L117,759 L116,809 L117,810 L176,810 L177,809 L177,797 L175,796 L133,797 L130,794 L130,734 L131,732 L130,731Z",
        "M3,731 L3,787 L2,788 L3,790 L2,805 L3,806 L2,809 L3,810 L52,810 L65,805 L70,799 L72,794 L72,782 L70,777 L64,771 L60,769 L67,761 L69,754 L68,745 L65,739 L58,733 L52,731Z",
        "M17,777 L19,775 L48,775 L53,777 L57,781 L58,789 L57,792 L50,797 L18,797 L17,796Z",
        "M17,744 L18,743 L47,743 L54,749 L55,755 L54,758 L49,763 L46,764 L19,764 L17,762Z",
        "M699,731 L684,739 L674,751 L671,758 L669,769 L672,785 L679,797 L692,807 L706,811 L719,811 L727,809 L740,802 L747,795 L752,786 L755,774 L755,767 L752,755 L746,745 L739,738 L731,733 L721,730Z",
        "M705,744 L716,743 L727,747 L733,752 L739,763 L740,768 L739,777 L735,786 L729,792 L719,797 L706,797 L695,792 L690,787 L686,780 L684,769 L687,758 L695,749Z",
        "M361,731 L350,736 L345,740 L335,753 L332,762 L332,779 L335,788 L344,800 L359,809 L367,811 L381,811 L390,809 L406,799 L401,792 L395,789 L392,792 L381,797 L368,797 L362,795 L351,785 L347,776 L347,765 L352,754 L357,749 L364,745 L370,743 L379,743 L388,746 L396,752 L405,742 L400,737 L388,731 L384,730Z"
    ]

    private static func path(_ outlines: [String]) -> Path {
        Path { path in
            for outline in outlines {
                let points = outline
                    .split(whereSeparator: { "MLZ ".contains($0) })
                    .compactMap(point)
                guard !points.isEmpty else { continue }
                path.addLines(points)
                path.closeSubpath()
            }
        }
    }

    private static func point(_ pair: Substring) -> CGPoint? {
        let parts = pair.split(separator: ",")
        guard parts.count == 2, let x = Double(parts[0]), let y = Double(parts[1]) else { return nil }
        return CGPoint(x: x, y: y)
    }
}

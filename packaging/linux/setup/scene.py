"""Render the Windows setup's Landscape and LakeMotion directly from its XAML."""
import math
import xml.etree.ElementTree as ET

import cairo
import gi
gi.require_version("Rsvg", "2.0")
from gi.repository import Rsvg

X = "{http://schemas.microsoft.com/winfx/2006/xaml}"


def color(value):
    if len(value) == 9:
        return "#" + value[3:], int(value[1:3], 16) / 255
    return value, 1


def shape(item, pine):
    """WPF path data uses SVG path syntax. Preserve relative gradient bounds."""
    attr = item.attrib
    tag = item.tag
    if tag in ("Rectangle", "Ellipse"):
        x, y = float(attr.get("Canvas.Left", 0)), float(attr.get("Canvas.Top", 0))
        w, h = float(attr["Width"]), float(attr["Height"])
        if tag == "Ellipse":
            geometry = f'ellipse cx="{x+w/2}" cy="{y+h/2}" rx="{w/2}" ry="{h/2}"'
        else:
            geometry = f'rect x="{x}" y="{y}" width="{w}" height="{h}"'
    else:
        assert tag == "Path", tag
        geometry = 'path d="' + attr["Data"].replace("{StaticResource Pine}", pine) + '"'
    paint, alpha = color(attr.get("Fill", "none"))
    defs = ""
    brush = item.find(f"{tag}.Fill")
    if brush is not None:
        g = brush[0]
        if g.tag == "LinearGradientBrush":
            x1, y1 = g.get("StartPoint").split(",")
            x2, y2 = g.get("EndPoint").split(",")
            kind = "linearGradient"
            points = f'x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}"'
        else:
            assert g.tag == "RadialGradientBrush"
            kind, points = "radialGradient", ""
        defs = f'<defs><{kind} id="paint" {points}>'
        for stop in g:
            rgb, a = color(stop.get("Color"))
            defs += f'<stop offset="{stop.get("Offset")}" stop-color="{rgb}" stop-opacity="{a}"/>'
        defs += f'</{kind}></defs>'
        paint = "url(#paint)"
    stroke, thickness = attr.get("Stroke", "none"), attr.get("StrokeThickness", "1")
    if "RenderTransform" in attr:
        geometry += f' transform="matrix({attr["RenderTransform"]})"'
    svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="500" height="640">{defs}'
           f'<{geometry} fill="{paint}" fill-rule="evenodd" fill-opacity="{alpha}" '
           f'stroke="{stroke}" stroke-width="{thickness}"/></svg>')
    # Record resolution-independent Cairo paths once, including the meteor tail
    # outside the visible canvas. The viewport is clipped after translation.
    surface = cairo.RecordingSurface(cairo.CONTENT_COLOR_ALPHA, None)
    rect = Rsvg.Rectangle()
    rect.width, rect.height = 500, 640
    Rsvg.Handle.new_from_data(svg.encode()).render_document(cairo.Context(surface), rect)
    return surface


def seconds(value):
    return float(value.split(":")[-1])


def motion(storyboard, elapsed):
    props = {}
    for anim in storyboard:
        if anim.tag == "ParallelTimeline":
            t = (elapsed - seconds(anim.get("BeginTime"))) % seconds(anim.get("Duration"))
            for child in anim:
                if child.tag == "DoubleAnimationUsingKeyFrames":
                    keys = [(seconds(k.get("KeyTime")), float(k.get("Value"))) for k in child]
                    for (start, a), (end, b) in zip(keys, keys[1:]):
                        if start <= t < end:
                            props["Meteor", "Opacity"] = a + (b-a)*(t-start)/(end-start)
                else:
                    props["Streak", child.get("Storyboard.TargetProperty")] = (
                        min(t / seconds(child.get("Duration")), 1) * float(child.get("To")))
            continue
        phase = 1 - abs((elapsed / seconds(anim.get("Duration"))) % 2 - 1)
        if anim.get("AccelerationRatio") == ".5":
            phase = 2*phase**2 if phase < .5 else 1 - 2*(1-phase)**2
        a, b = float(anim.get("From")), float(anim.get("To"))
        props[anim.get("Storyboard.TargetName"), anim.get("Storyboard.TargetProperty")] = a + (b-a)*phase
    return props


class Scene:
    text = "#F7FBFF"
    tag = "#B9E7FF"
    subtitle = "S T R E A M I N G   C L I E N T"
    duration = 2.4
    positions = (-30, 8, 110)

    def __init__(self, data):
        root = ET.fromstring(data)
        for item in root.iter():
            item.tag = item.tag.split("}")[-1]
        self.story = root.find(f".//Storyboard[@{X}Key='LakeMotion']")
        self.lake = root.find(f".//Viewbox[@{X}Name='Landscape']/Canvas")
        pine = self.lake.find("Canvas.Resources/Geometry").text
        background = self.lake.find("Canvas.Background")
        background.tag = "Rectangle.Fill"
        sky = ET.Element("Rectangle", Width="440", Height="640")
        sky.append(background)
        self.lake.remove(background)
        self.lake.insert(0, sky)
        self.surfaces = {item: shape(item, pine) for item in self.lake.iter()
                         if item.tag in ("Path", "Ellipse", "Rectangle")}

    @staticmethod
    def ease(t):
        return (1 - math.cos(math.pi*t)) / 2

    def draw(self, ctx, w, h, elapsed, position):
        scale = max(w/440, h/640)
        ctx.translate((w-440*scale)/2, (h-640*scale)/2)
        ctx.scale(scale, scale)
        props = motion(self.story, elapsed) if elapsed is not None else {}
        self.paint(ctx, self.lake, props, position if elapsed is not None else 0)

    def paint(self, ctx, item, props, position):
        name = item.get(X+"Name")
        opacity = props.get((name, "Opacity"), float(item.get("Opacity", 1)))
        if opacity == 0:
            return
        ctx.save()
        if name == "Sailboat":
            ctx.translate(position, 0)
        # Cairo composes matrices in the reverse order to WPF's TransformGroup.
        transforms = item.find(item.tag + ".RenderTransform")
        if transforms is not None:
            for transform in reversed(list(transforms.iter())):
                key = transform.get(X+"Name")
                if transform.tag == "TranslateTransform":
                    ctx.translate(props.get((key, "X"), 0), props.get((key, "Y"), 0))
                elif transform.tag == "RotateTransform":
                    x, y = float(transform.get("CenterX")), float(transform.get("CenterY"))
                    ctx.translate(x, y)
                    ctx.rotate(math.radians(props.get((key, "Angle"), 0)))
                    ctx.translate(-x, -y)
        if item.tag == "Canvas":
            if opacity != 1:
                ctx.push_group()
            for child in item:
                if child.tag == "Canvas" or child in self.surfaces:
                    self.paint(ctx, child, props, position)
            if opacity != 1:
                ctx.pop_group_to_source()
                ctx.paint_with_alpha(opacity)
        else:
            ctx.set_source_surface(self.surfaces[item])
            ctx.paint_with_alpha(opacity)
        ctx.restore()

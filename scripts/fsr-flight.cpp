// Original scrolling flight scene for direct_wayland_replay. Each row of
// the input has RTP ticks, receipt and assembly times, and an optional
// capture-to-receipt delay. All times after RTP are in microseconds.
// Output is 2560x1440 BGR0. Sample the camera by source time, never frame ID.
#include <cairo/cairo.h>
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <initializer_list>
#include <random>
#include <sstream>
#include <string>
#include <utility>
using Point = std::pair<double, double>;
using Surface = cairo_surface_t*;
static cairo_t *ctx;
static std::mt19937 rng(3317);
static double rnd(double n) { return n * (rng() / 4294967296.); }
static Surface layer() {
    auto s = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, 2560, 1440);
    ctx = cairo_create(s);
    cairo_scale(ctx, 2, 2);
    return s;
}
static void ink(int c, double a = 1) {
    cairo_set_source_rgba(ctx, (c >> 16)/255., ((c >> 8)&255)/255., (c&255)/255., a);
}
static void box(double x, double y, double w, double h, int c, double a = 1) {
    ink(c, a); cairo_rectangle(ctx, x, y, w, h); cairo_fill(ctx);
}
static void dot(double x, double y, double r, int c, double a = 1) {
    ink(c,a); cairo_arc(ctx,x,y,r,0,2*M_PI); cairo_fill(ctx);
}
static void path(int c, std::initializer_list<Point> points, double width = 0, double alpha = 1) {
    ink(c,alpha); cairo_new_path(ctx);
    for (auto [x,y] : points) cairo_line_to(ctx,x,y);
    if (width > 0) { cairo_set_line_width(ctx,width); cairo_stroke(ctx); }
    else cairo_fill(ctx);
}
static void fade(double start, double end, std::initializer_list<std::pair<double,int>> colors) {
    auto g = cairo_pattern_create_linear(0,start,0,end);
    for (auto [t,c]: colors)
        cairo_pattern_add_color_stop_rgb(g,t,(c>>16)/255.,((c>>8)&255)/255.,(c&255)/255.);
    cairo_set_source(ctx,g); cairo_paint(ctx); cairo_pattern_destroy(g);
}
static void text(double x, double y, double size, const char *s, int color) {
    cairo_select_font_face(ctx,"DejaVu Sans",CAIRO_FONT_SLANT_NORMAL,CAIRO_FONT_WEIGHT_BOLD);
    cairo_set_font_size(ctx,size); ink(color); cairo_move_to(ctx,x,y); cairo_show_text(ctx,s);
}
static void paint(Surface s, double x) {
    cairo_save(ctx);
    cairo_identity_matrix(ctx);
    cairo_set_source_surface(ctx,s,2*x,0);
    auto p=cairo_get_source(ctx);
    cairo_pattern_set_extend(p,CAIRO_EXTEND_REPEAT);
    cairo_pattern_set_filter(p,CAIRO_FILTER_BILINEAR);
    cairo_paint(ctx);
    cairo_restore(ctx);
}
static Surface horizon() {
    auto s=layer();
    fade(0,720,{{0,0x111536},{.23,0x34326e},{.46,0xae587f},{.62,0xff986a},{.71,0xffda91},{1,0x5d4666}});
    for(int i=0;i<610;++i) {
        double x=rnd(1280), y=rnd(320), r=.22+rnd(.76);
        dot(x,y,r,0xfff6dc,.88*(1-y/360));
        if(i%36==0) { box(x-3,y,6,.32,0xdaf9ff,.75); box(x,y-3,.32,6,0xdaf9ff,.75); }
    }
    cairo_save(ctx);
    cairo_translate(ctx,935,249); cairo_rotate(ctx,-.265); cairo_scale(ctx,1,.155);
    for(int i=0;i<8;i++) {
        cairo_arc(ctx,0,0,259+i*5,0,2*M_PI);
        ink(0xffc0a0,i==5?.64:.21); cairo_set_line_width(ctx,i==5?2:4); cairo_stroke(ctx);
    }
    cairo_restore(ctx);
    cairo_save(ctx);
    cairo_arc(ctx,935,249,149,0,2*M_PI); cairo_clip(ctx);
    fade(100,398,{{0,0xffedc2},{.3,0xffb280},{.8,0xf97672},{1,0xe36d80}});
    for(int i=0;i<32;i++) box(780,105+rnd(278),320,rnd(6),0xffecbf,rnd(.19));
    cairo_restore(ctx);
    cairo_save(ctx);
    cairo_translate(ctx,935,249); cairo_rotate(ctx,-.265); cairo_scale(ctx,1,.155);
    for(int i=0;i<7;++i) {
        cairo_arc(ctx,0,0,266+4*i,0,M_PI);
        ink(i==6?0xffe1ac:0x924273,i==6?.76:.37); cairo_set_line_width(ctx,3); cairo_stroke(ctx);
    }
    cairo_restore(ctx);
    dot(689,145,20,0xffc3a0); dot(684,141,18,0x754378);
    for (int i=0; i<102; ++i) {
        double x=rnd(1280), y=210+rnd(240), len=15+rnd(195);
        path(0xffc197,{{x,y},{x+len*.7,y-rnd(6)},{x+len,y},{x+len*.4,y+1}},0,.08+rnd(.27));
    }
    cairo_destroy(ctx); return s;
}
static Surface ridge(int base, int height, int rock, int light, int shadow) {
    auto s=layer();
    for (int i=0;i<16;i++) {
        double cx=80*i, y=base-height*(.1+rnd(.9)), w=70+rnd(150);
        for(int tile=-1;tile<=1;++tile) {
            double x=cx+tile*1280;
            path(rock,{{x-w,base+25.},{x-w*.51,y+(base-y)*.48},{x-w*.31,y+(base-y)*.4},
                       {x,y},{x+w*.17,y+(base-y)*.21},{x+w*.31,y+(base-y)*.25},{x+w,base+25.}});
            path(light,{{x,y},{x+w*.17,y+(base-y)*.21},{x+w*.31,y+(base-y)*.25},
                        {x+w,base+25.},{x+w*.21,y+(base-y)*.44},{x+w*.27,y+(base-y)*.65}});
            path(shadow,{{x,y},{x-w*.12,y+(base-y)*.42},{x-w*.31,y+(base-y)*.4},{x-w*.51,y+(base-y)*.48}});
        }
    }
    box(0,base+19,1280,720-base,rock); cairo_destroy(ctx); return s;
}
static Surface skyline(bool near) {
    auto s=layer();
    const int face=near?0x192441:0x533c61, side=near?0x303356:0x795175;
    double y0=near?632:551;
    for (int i=0;i<(near?27:58);++i) {
        double w=near?23+rnd(56):9+rnd(31);
        double x=rnd(1280-w), y=y0-25-rnd(near?121:101);
        if (i%9==0) y-=95;
        box(x,y,w,720-y,face); box(x+w*.72,y,w*.28,720-y,side);
        box(x+w-1.7,y,1.7,720-y,0xff987d,.75);
        box(x+3,y-7,w*.56,7,face); box(x+6,y-12,w*.3,5,side);
        if(i%3==0) {
            box(x+w*.4,y-51,1.3,48,face); dot(x+w*.4+.5,y-51,1.6,0xff8b6a);
            box(x+2,y+8,1.5,33,0x5af6e0);
        }
        for(double v=y+6;v<y0+40;v+=near?8:5)
            for(double u=x+4;u<x+w*.7-3;u+=near?8:5)
                if (rnd(1)<.48) box(u,v,near?4:2,near?2:1.3,rnd(1)<.8?0xffbf84:0x6ef4f1,.3+rnd(.68));
        if(near && i%4==0) {
            box(x+3,y+19,13,45,0x0d162d);box(x+4,y+20,11,43,0xe2547b);
            for(int a=0;a<4;a++) box(x+6,y+24+a*9,7,4,0xffd6ae);
        }
    }
    box(0,y0,1280,720-y0,face); cairo_destroy(ctx); return s;
}
static Surface track() {
    auto s=layer();
    for (int i=0;i<10;++i) {
        double x=i*128.+7;
        path(0x101329,{{x,711},{x+77,648},{x+93,648},{x+14,711}});
        box(x,572,6,144,0x0d1428); box(x-2,571,10,18,0x192743);
        box(x-1,572,8,4,0x5afbf1);
        for(int j=0;j<5;j++) box(x+19+j*13,631,9,2,0xffb160);
    }
    box(0,600,1280,4,0x131a31);box(0,621,1280,6,0x0b152e);box(0,625,1280,2,0x66e9e4);
    box(0,638,1280,16,0x0a1027);box(0,694,1280,26,0x0a1027);
    for(int i=0;i<40;i++)box(i*32,648,23,1.5,0x2d3f61);
    cairo_destroy(ctx);return s;
}
static void ship(double t) {
    cairo_save(ctx); cairo_translate(ctx,424+24*std::sin(.91*t),358+21*std::sin(1.25*t));
    cairo_rotate(ctx,.035*std::cos(1.25*t));
    for(int i=0;i<3;++i) {
        double y=8*i-4;
        double pulse = std::sin(13*t+i);
        path(0x5bf8ff,{{-263.-17*pulse,y+1},{-68,y-6},{-68,y+7}},0,.28);
        path(0x9dffff,{{-184.-5*pulse,y},{-71,y-2},{-71,y+3}});
    }
    path(0x141830,{{-100,13},{-122,-44},{-91,-40},{-27,-12},{22,-16},{93,5},{117,13},{39,27},{-64,22}});
    path(0xf45947,{{-92,1},{-118,-40},{-95,-37},{-26,-9}});
    path(0xffebd0,{{-103,-12},{-83,-10},{-57,2},{-5,-27},{32,-25},{99,6},{26,16},{-81,11}});
    path(0xd53e42,{{41,-7},{111,12},{46,14},{16,10}});
    path(0x142743,{{-22,-12},{-5,-25},{30,-23},{64,-7},{47,-4}});
    path(0x67e5f1,{{-7,-21},{30,-20},{49,-10},{1,-13}});
    path(0x6e7598,{{-54,8},{96,14},{34,23},{-43,20}});
    path(0x18243b,{{-28,5},{21,7},{-70,51},{-100,44}});
    path(0xf9d8b1,{{-28,8},{9,8},{-68,45},{-89,42}});
    path(0xf45f49,{{-64,27},{-48,33},{-68,45},{-89,42}});
    box(-91,-4,31,19,0x172037);box(-94,-2,7,16,0x64ffff);box(-55,1,16,3,0xd04c47);
    for(int j=0;j<3;j++)box(-79+6*j,1,3,9,0x52657d);
    cairo_restore(ctx);
}
static void hud() {
    box(41,35,3,46,0x73ffed);text(54,51,15,"K E S T R E L   /   0 7",0xf0f8ff);
    for(int i=0;i<12;i++) box(54+15*i,62,12,9,i<10?0x65eee6:0x4a5581);
    text(1054,51,15,"S K Y L I N E    R U N",0xffe4cd);
    box(1055,62,180,2,0xfbceb1,.5);box(1055,62,82,2,0xffbea0);
    for(int i=-5;i<=5;i++)box(640+i*22,34,1.4,i%5?5:12,0xffe5d1,.75);
    path(0xffda86,{{635,52},{645,52},{640,58}});
    for(int k:{-1,1}) {
        path(0xaffff8,{{640.+14*k,345},{640.+20*k,345},{640.+20*k,375},{640.+14*k,375}},1.7,.9);
        box(640+22*k,359,16*k,1.8,0xaffff8);
    }
    dot(640,360,2,0xffffff);
}
int main(int argc,char** argv) {
    if(argc!=2) return 2;
    std::ifstream times(argv[1]);
    auto sky=horizon(), far=ridge(495,228,0x855276,0xd87c81,0x71486a);
    auto rock=ridge(532,145,0x473b62,0x9e5a70,0x343458);
    auto city=skyline(false), towers=skyline(true), rail=track(), out=layer();
    std::string line;
    while(std::getline(times,line)) {
        std::istringstream row(line);
        double ticks,receive,assembled;
        if(!(row>>ticks>>receive>>assembled)) return 1;
        if(!(row>>std::ws).eof()) {
            unsigned lead;
            if(!(row>>lead) || lead>=5000000 || !(row>>std::ws).eof()) return 1;
        }
        double t=ticks/90000.;
        paint(sky,0); paint(far,-37*t); paint(rock,-79*t); paint(city,-143*t); paint(towers,-265*t);
        ship(t); paint(rail,-634*t); hud();
        cairo_surface_flush(out);
        if(std::fwrite(cairo_image_surface_get_data(out),4,2560*1440,stdout)!=2560*1440) return 3;
    }
    cairo_destroy(ctx);
    for(auto s:{out,rail,towers,city,rock,far,sky}) cairo_surface_destroy(s);
    return times.eof()?0:1;
}

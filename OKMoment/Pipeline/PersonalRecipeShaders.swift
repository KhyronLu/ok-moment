// Ported verbatim from ColorStyleKit-MyRecipes-iPhone-20261110 spatial/color shaders.
// The additional copy kernel only handles CI input/output region offsets.
import Foundation

enum PersonalRecipeShaders {
    static let source = #"""
#include <metal_stdlib>
using namespace metal;

struct Params { uint size; float amount; };
inline float3 node(device const float4 *lut, uint3 p, uint n) {
    return lut[(p.z * n + p.y) * n + p.x].rgb;
}
inline float3 tetra(device const float4 *lut, float3 x, uint n) {
    float3 p = clamp(x, 0.0f, 1.0f) * float(n - 1);
    uint3 i = min(uint3(floor(p)), uint3(n - 2));
    float3 f = p - float3(i);
    // Stable descending order, red wins ties, then green, then blue.
    uint a = 0, b = 1, c = 2, tmp;
    if (f[b] > f[a]) { tmp = a; a = b; b = tmp; }
    if (f[c] > f[b]) { tmp = b; b = c; c = tmp; }
    if (f[b] > f[a]) { tmp = a; a = b; b = tmp; }
    float3 out = node(lut, i, n) * (1.0f - f[a]);
    i[a]++; out += node(lut, i, n) * (f[a] - f[b]);
    i[b]++; out += node(lut, i, n) * (f[b] - f[c]);
    i[c]++; out += node(lut, i, n) * f[c];
    return clamp(out, 0.0f, 1.0f);
}
kernel void colorStyle(texture2d<float, access::read> input [[texture(0)]],
                       texture2d<float, access::write> output [[texture(1)]],
                       device const float4 *lut [[buffer(0)]],
                       constant Params &p [[buffer(1)]], uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= input.get_width() || gid.y >= input.get_height()) return;
    float4 src = input.read(gid); // rgba8Unorm, NOT *_sRGB: already encoded sRGB numbers.
    if (src.a <= 0.0f) { output.write(float4(0), gid); return; }
    float3 x = clamp(src.rgb / src.a, 0.0f, 1.0f);
    float3 y = mix(x, tetra(lut, x, p.size), clamp(p.amount, 0.0f, 1.0f));
    // Match the website's floor(v*255+0.5), then store premultiplied alpha.
    y = floor(y * 255.0f + 0.5f) / 255.0f;
    output.write(float4(y * src.a, src.a), gid);
}

#include <metal_stdlib>
using namespace metal;
inline int reflect101(int p, int n) {
    if(n<=1)return 0;
    int period=2*(n-1); p=((p%period)+period)%period;
    return p<n?p:period-p;
}
kernel void recipeShade(texture2d<float,access::read> src[[texture(0)]],texture2d<float,access::write> dst[[texture(1)]],
                        constant float &k[[buffer(0)]],uint2 p[[thread_position_in_grid]]) {
    if(p.x>=dst.get_width()||p.y>=dst.get_height())return;
    float4 v=src.read(p); float3 c=v.a>0?v.rgb/v.a:float3(0);
    float2 center=float2(dst.get_width()-1,dst.get_height()-1)*0.5f;
    float r2=dot(float2(p)-center,float2(p)-center)/max(dot(center,center),1.0f);
    float y=dot(c,float3(.2126f,.7152f,.0722f));
    float yn=k<1?y*(1-(1-k)*r2):y+r2*min((k-1)*y,1-y);
    // Web quantizes after display shading, before clarity.
    c=floor(clamp(c+yn-y,0.0f,1.0f)*255.0f+0.5f)/255.0f;
    dst.write(float4(c*v.a,v.a),p);
}
kernel void recipeLuma(texture2d<float,access::read> src[[texture(0)]],texture2d<float,access::write> dst[[texture(1)]],uint2 p[[thread_position_in_grid]]) {
    if(p.x>=dst.get_width()||p.y>=dst.get_height())return;
    float4 v=src.read(p); dst.write(float4(v.a>0?dot(v.rgb/v.a,float3(.299f,.587f,.114f)):0),p);
}
kernel void recipeBlur(texture2d<float,access::read> src[[texture(0)]],texture2d<float,access::write> dst[[texture(1)]],
                       device const float *w[[buffer(0)]],constant int2 &cfg[[buffer(1)]],uint2 p[[thread_position_in_grid]]) {
    if(p.x>=dst.get_width()||p.y>=dst.get_height())return;
    float v=0; for(int i=-cfg.x;i<=cfg.x;i++) {
        int2 q=int2(p)+(cfg.y==0?int2(i,0):int2(0,i));
        q=int2(reflect101(q.x,src.get_width()),reflect101(q.y,src.get_height()));
        v+=src.read(uint2(q)).r*w[i+cfg.x];
    } dst.write(float4(v),p);
}
kernel void recipeResize(texture2d<float,access::read> src[[texture(0)]],texture2d<float,access::write> dst[[texture(1)]],uint2 p[[thread_position_in_grid]]) {
    if(p.x>=dst.get_width()||p.y>=dst.get_height())return;
    float2 pos=(float2(p)+.5f)*float2(src.get_width(),src.get_height())/float2(dst.get_width(),dst.get_height())-.5f;
    int2 lo=int2(floor(pos)); float2 f=pos-float2(lo); float v=0;
    for(int y=0;y<2;y++)for(int x=0;x<2;x++) {
        int2 q=clamp(lo+int2(x,y),int2(0),int2(src.get_width()-1,src.get_height()-1));
        v+=src.read(uint2(q)).r*(x?f.x:1-f.x)*(y?f.y:1-f.y);
    } dst.write(float4(v),p);
}
kernel void recipeArea(texture2d<float,access::read> src[[texture(0)]],texture2d<float,access::write> dst[[texture(1)]],uint2 p[[thread_position_in_grid]]) {
    if(p.x>=dst.get_width()||p.y>=dst.get_height())return;
    float2 scale=float2(src.get_width(),src.get_height())/float2(dst.get_width(),dst.get_height());
    float2 start=float2(p)*scale,end=float2(p+1)*scale;
    float value=0;
    for(int y=int(floor(start.y));y<int(ceil(end.y));y++)for(int x=int(floor(start.x));x<int(ceil(end.x));x++) {
        float weight=max(0.0f,min(float(x+1),end.x)-max(float(x),start.x))*max(0.0f,min(float(y+1),end.y)-max(float(y),start.y));
        uint2 q=uint2(clamp(x,0,int(src.get_width()-1)),clamp(y,0,int(src.get_height()-1)));
        value+=src.read(q).r*weight;
    }
    dst.write(float4(value/(scale.x*scale.y)),p);
}
kernel void recipeBand(texture2d<float,access::read> prev[[texture(0)]],texture2d<float,access::read> cur[[texture(1)]],
                       texture2d<float,access::read> accum[[texture(2)]],texture2d<float,access::write> dst[[texture(3)]],
                       constant float2 &cfg[[buffer(0)]],uint2 p[[thread_position_in_grid]]) {
    if(p.x>=dst.get_width()||p.y>=dst.get_height())return;
    float a=cfg.y>0?accum.read(p).r:0;
    dst.write(float4(a+cfg.x*(prev.read(p).r-cur.read(p).r)),p);
}
kernel void recipeClarityOutput(texture2d<float,access::read> src[[texture(0)]],texture2d<float,access::read> delta[[texture(1)]],
                                texture2d<float,access::write> dst[[texture(2)]],uint2 p[[thread_position_in_grid]]) {
    if(p.x>=dst.get_width()||p.y>=dst.get_height())return;
    float4 v=src.read(p); float3 c=v.a>0?v.rgb/v.a:float3(0);
    c=floor(clamp(c+delta.read(p).r,0.0f,1.0f)*255.0f+.5f)/255.0f;
    dst.write(float4(c*v.a,v.a),p);
}
struct Detail { float4 edge; float4 flat; };
kernel void recipeDetail(texture2d<float,access::read> src[[texture(0)]],texture2d<float,access::read> y[[texture(1)]],
 texture2d<float,access::read> a[[texture(2)]],texture2d<float,access::read> b[[texture(3)]],
 texture2d<float,access::read> c[[texture(4)]],texture2d<float,access::read> d[[texture(5)]],
 texture2d<float,access::write> dst[[texture(6)]],constant Detail &cfg[[buffer(0)]],uint2 p[[thread_position_in_grid]]) {
    if(p.x>=dst.get_width()||p.y>=dst.get_height())return;
    float mean=0,sq=0;
    for(int yy=-2;yy<=2;yy++)for(int xx=-2;xx<=2;xx++) {
        uint2 q=uint2(reflect101(int(p.x)+xx,b.get_width()),reflect101(int(p.y)+yy,b.get_height()));
        float t=b.read(q).r*255.0f; mean+=t/25.0f; sq+=t*t/25.0f;
    }
    float weight=clamp((sqrt(max(sq-mean*mean,0.0f))-4.0f)/8.0f,0.0f,1.0f);
    float4 bands=float4(y.read(p).r-a.read(p).r,a.read(p).r-b.read(p).r,b.read(p).r-c.read(p).r,c.read(p).r-d.read(p).r);
    float delta=dot(bands,mix(cfg.flat-1.0f,cfg.edge-1.0f,weight));
    float4 v=src.read(p); float3 color=v.a>0?v.rgb/v.a:float3(0);
    // camera_detail uses uint8 truncation, not +0.5 rounding.
    color=floor(clamp(color+delta,0.0f,1.0f)*255.0f)/255.0f;
    dst.write(float4(color*v.a,v.a),p);
}
kernel void recipeMix(texture2d<float,access::read> original[[texture(0)]],texture2d<float,access::read> recipe[[texture(1)]],
 texture2d<float,access::write> dst[[texture(2)]],constant float &amount[[buffer(0)]],uint2 p[[thread_position_in_grid]]) {
    if(p.x>=dst.get_width()||p.y>=dst.get_height())return;
    float4 v=mix(original.read(p),recipe.read(p),amount);
    dst.write(v,p);
}

kernel void personalCopy(texture2d<float,access::read> src [[texture(0)]],
                         texture2d<float,access::write> dst [[texture(1)]],
                         constant int2 &offset [[buffer(0)]], uint2 p [[thread_position_in_grid]]) {
    if(p.x>=dst.get_width() || p.y>=dst.get_height()) return;
    int2 q=int2(p)+offset;
    if(any(q<int2(0)) || q.x>=int(src.get_width()) || q.y>=int(src.get_height())) {
        dst.write(float4(0),p); return;
    }
    dst.write(src.read(uint2(q)),p);
}

"""#
}

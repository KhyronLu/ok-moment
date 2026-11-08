import Foundation

/// Scalar shader formulas ported from the frozen executable GLSL reference.
/// All intermediate storage/dispatch order is defined by PajiColor13Renderer.
enum PajiColor13Shaders {
    static let uniformSlots = 56
    static let uniformIndices: [String: Int] = ["outputSize": 0, "outputEncoded": 1, "reducedMap": 2, "mapSize": 3, "mode": 4, "inputSize": 5, "origin": 6, "inputEncoded": 7, "exposure": 8, "brilliance": 9, "highlights": 10, "shadows": 11, "contrast": 12, "brightness": 13, "blackPoint": 14, "saturation": 15, "vibrance": 16, "warmth": 17, "tint": 18, "exposureFactors": 19, "highlightFactors": 20, "shadowSoftening": 21, "imageSize": 22, "colorPadding": 23, "colorTileOrigin": 24, "colorTileSize": 25, "blurOrigin": 26, "blurSize": 27, "gridSize": 28, "inputOrigin": 29, "outputOrigin": 30, "direction": 31, "factors": 32, "weights": 33, "sourceSize": 43, "sourceOrigin": 44, "sharpPadding": 45, "useSharpen": 46, "definition": 47, "sampleLimit": 48, "sharpRadius": 49, "tileOrigin": 50, "tileSize": 51, "colorSize": 52, "sharpAmounts": 53, "readChannel": 54, "writeChannel": 55]
    static let source = #"""
#include <metal_stdlib>
using namespace metal;
template<typename T> auto lessThan(T a,T b) { return a<b; }
template<typename T> auto equal(T a,T b) { return a==b; }

struct S_convert_frag {
texture2d<float> source,auxiliary,extra,lightStatistics;
constant float4* u;float4 gl_FragCoord,outputColor;
float4 sampleNative(texture2d<float> image, float2 uv) {
    int2 size=int2(image.get_width(),image.get_height());float2 p=uv*float2(size);
    if(all(abs(fract(p)-0.5f)<float2(0.001f))) return image.read(uint2(clamp(int2(floor(p)),int2(0),size-1)));
    constexpr sampler linearSampler(coord::normalized,address::clamp_to_edge,filter::linear);
    return image.sample(linearSampler,uv);
}
float4 readSource(float2 uv) { return sampleNative(source,uv); }
float4 readAuxiliary(float2 uv) { return sampleNative(auxiliary,uv); }
float4 readExtra(float2 uv) { return sampleNative(extra,uv); }
float4 readStatistics(float2 uv) { return sampleNative(lightStatistics,uv); }
void writeColor(float4 color) { outputColor=color; }
float max3(float3 c) { return max(max(c.r, c.g), c.b); }
float sum3(float3 c) { return c.r + c.g + c.b; }
float smooth01(float t) { t = clamp(t, 0.0, 1.0); return t*t*(3.0-2.0*t); }
float3 linearToSrgb(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(1.055*pow(a, float3(0.4166667))-0.055,
                        12.92*a, 1.0-step(float3(0.0031308),a));
}
float3 srgbToLinear(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(pow((a+0.055)/1.055, float3(2.4)),
                        a/12.92, 1.0-step(float3(0.04045),a));
}
float3 roundToHalf(float3 c) { return float3(half3(c)); }
float3 sharpenCombine(float3 rgb, float4 blurs, float edge) {
    float y = blurs.r;
    float3 result = y*y + float3x3(float3(0.701428, -0.299276, -0.297756),float3(
                            -0.588161, 0.413317, -0.5857185),float3(
                            -0.113745, -0.113905, 0.884027))*rgb;
    return mix(rgb, result, edge);
}
float2 sampleLocalMap(float2 uv, float3 linearRgb, bool definitionMap) {
    if (!(bool(u[2].x))) {
        if (definitionMap) return readStatistics(uv).rr;
        return (definitionMap ? readStatistics(uv) : readAuxiliary(uv)).rg;
    }
    float gray = clamp(sum3(linearToSrgb(linearRgb))*0.3333,0.0,1.0);
    float2 p = uv*(u[3].xy)-0.5, base = floor(p), fraction = p-base;
    float2 result = float2(0.0);
    float total = 0.0;
    for (int y=0; y<2; ++y) {
        for (int x=0; x<2; ++x) {
            float2 sampleUv = (base+float2(float(x),float(y))+0.5)/(u[3].xy);
            float4 sampleValue = definitionMap ? readStatistics(sampleUv) : readAuxiliary(sampleUv);
            float weight = (x == 0 ? 1.0-fraction.x : fraction.x)
                         * (y == 0 ? 1.0-fraction.y : fraction.y)
                         * exp(-(sampleValue.b-gray)*(sampleValue.b-gray)*22.2222222222222);
            result += sampleValue.rg*weight;
            total += weight;
        }
    }
    return result/max(total,1.0e-12);
}
void run() {
    float2 uv = (gl_FragCoord.xy + (u[6].xy))/(u[5].xy);
    float4 c = readSource(uv);
    if ((int(u[4].x)) == 0) {
        c.rgb = srgbToLinear(c.rgb);
    } else {
        c.rgb = linearToSrgb(c.rgb);
    }
    writeColor(float4(c.rgb,1.0));
}

};
kernel void paji_convert_frag(texture2d<float> source [[texture(0)]],texture2d<float> auxiliary [[texture(1)]],texture2d<float> extra [[texture(2)]],texture2d<float> lightStatistics [[texture(3)]],texture2d<float,access::write> output [[texture(4)]],constant float4* u [[buffer(0)]],uint2 gid [[thread_position_in_grid]]) {
 if(gid.x>=output.get_width() || gid.y>=output.get_height()) return;
 S_convert_frag shader={source,auxiliary,extra,lightStatistics,u,float4(float2(gid)+0.5f,0,1),float4(0)};
 shader.run();output.write(shader.outputColor,gid);
}

struct S_global_frag {
texture2d<float> source,auxiliary,extra,lightStatistics;
constant float4* u;float4 gl_FragCoord,outputColor;
float4 sampleNative(texture2d<float> image, float2 uv) {
    int2 size=int2(image.get_width(),image.get_height());float2 p=uv*float2(size);
    if(all(abs(fract(p)-0.5f)<float2(0.001f))) return image.read(uint2(clamp(int2(floor(p)),int2(0),size-1)));
    constexpr sampler linearSampler(coord::normalized,address::clamp_to_edge,filter::linear);
    return image.sample(linearSampler,uv);
}
float4 readSource(float2 uv) { return sampleNative(source,uv); }
float4 readAuxiliary(float2 uv) { return sampleNative(auxiliary,uv); }
float4 readExtra(float2 uv) { return sampleNative(extra,uv); }
float4 readStatistics(float2 uv) { return sampleNative(lightStatistics,uv); }
void writeColor(float4 color) { outputColor=color; }
float max3(float3 c) { return max(max(c.r, c.g), c.b); }
float sum3(float3 c) { return c.r + c.g + c.b; }
float smooth01(float t) { t = clamp(t, 0.0, 1.0); return t*t*(3.0-2.0*t); }
float3 linearToSrgb(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(1.055*pow(a, float3(0.4166667))-0.055,
                        12.92*a, 1.0-step(float3(0.0031308),a));
}
float3 srgbToLinear(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(pow((a+0.055)/1.055, float3(2.4)),
                        a/12.92, 1.0-step(float3(0.04045),a));
}
float3 roundToHalf(float3 c) { return float3(half3(c)); }
float3 sharpenCombine(float3 rgb, float4 blurs, float edge) {
    float y = blurs.r;
    float3 result = y*y + float3x3(float3(0.701428, -0.299276, -0.297756),float3(
                            -0.588161, 0.413317, -0.5857185),float3(
                            -0.113745, -0.113905, 0.884027))*rgb;
    return mix(rgb, result, edge);
}
float2 sampleLocalMap(float2 uv, float3 linearRgb, bool definitionMap) {
    if (!(bool(u[2].x))) {
        if (definitionMap) return readStatistics(uv).rr;
        return (definitionMap ? readStatistics(uv) : readAuxiliary(uv)).rg;
    }
    float gray = clamp(sum3(linearToSrgb(linearRgb))*0.3333,0.0,1.0);
    float2 p = uv*(u[3].xy)-0.5, base = floor(p), fraction = p-base;
    float2 result = float2(0.0);
    float total = 0.0;
    for (int y=0; y<2; ++y) {
        for (int x=0; x<2; ++x) {
            float2 sampleUv = (base+float2(float(x),float(y))+0.5)/(u[3].xy);
            float4 sampleValue = definitionMap ? readStatistics(sampleUv) : readAuxiliary(sampleUv);
            float weight = (x == 0 ? 1.0-fraction.x : fraction.x)
                         * (y == 0 ? 1.0-fraction.y : fraction.y)
                         * exp(-(sampleValue.b-gray)*(sampleValue.b-gray)*22.2222222222222);
            result += sampleValue.rg*weight;
            total += weight;
        }
    }
    return result/max(total,1.0e-12);
}
float3 whiteBalance(float3 rgb) {
    rgb = float3x3(float3(0.615429622407401,0.114831839141528,0.011544126697221),float3(
               0.367479646665836,0.797943554457996,0.064077744191180),float3(
               0.016956659608091,0.087783443422360,0.924405601458102))*rgb;
    float3 c = pow(clamp(rgb,0.0,1.0),float3(0.25));
    float3 yiq = float3x3(float3(0.299,0.595716,0.211456),float3( 0.587,-0.274453,-0.522591),float3(
                    0.114,-0.321263,0.311135))*c;
    float temp = (u[17].x)*0.125, t = (u[18].x)*0.25;
    yiq.yz += pow(min(1.0,2.0*length(yiq.yz)),0.4)
             *float2(0.9615*temp+0.0385*t,0.1923*(t-temp));
    c = float3x3(float3(1.0,1.0,1.0),float3( 0.956296,-0.272122,-1.10699),float3(
             0.621024,-0.647381,1.70461))*yiq;
    c = pow(max(c,0.0),float3(4.0))+rgb-clamp(rgb,0.0,1.0);
    return float3x3(float3(1.777445503202045,-0.255296595099306,-0.004500433755654),float3(
                -0.822224875430495,1.380948853784730,-0.085456231694984),float3(
                0.045475917061484,-0.126454737973025,1.089973874037625))*c;
}
float3 localLight(float3 rgb, float2 light, float amount, bool shadow) {
    float3 c = clamp(rgb,0.0,1.0);
    float a = (light.r*3.4-1.2)*amount;
    float mean = sqrt(sum3(c)*0.33333);
    float3 polynomial;
    float strength, factor, pivot;
    if (shadow) {
        polynomial = a > 0.0 ? float3(0.0) : -a*a*float3(2.75,2.75,2.5);
        strength = a < 0.0 ? min(a*a,1.0) : 0.0;
        factor = 1.0+1.85*a*max(0.1-mean,0.0);
        pivot = 0.4;
    } else {
        polynomial = a > 0.0 ? float3(a*1.5) : a*float3(1.75,1.75,1.55);
        strength = min(amount,0.5);
        factor = 1.0;
        pivot = max(light.g,0.5);
    }
    float3 root = sqrt(clamp(factor*(c+polynomial*(c*c-c)),0.0,1.0));
    float weight = strength*(1.0-mean)*mean;
    float3 neutral = root+weight*(dot(root,float3(0.299,0.587,0.114))-pivot);
    float3 channelwise = root+weight*(root-pivot);
    return clamp(pow(max(0.2*channelwise+0.8*neutral,0.0),float3(2.0)),0.0,1.0)+rgb-c;
}
float3 globalShadows(float3 rgb) {
    float3 positive = max(rgb,0.0);
    float factor = dot(positive,float3(1.0,0.8,1.1))/max(0.001,sum3(rgb));
    float a = (u[11].x)*pow(min(factor,1.0),1.0-(u[11].x));
    float softening = (u[21].x);
    float3 exponent = mix(exp2(-a-rgb),float3(1.0),softening);
    float luma2 = max(max3(rgb),0.0), luma = sqrt(luma2);
    float3 channelwise = (1.0+a)*pow(positive*0.5,exponent)*2.0;
    float3 ycc = float3x3(float3(0.299,0.596,0.212),float3( 0.587,-0.2755,-0.523),float3(
                    0.114,-0.321,0.311))*rgb;
    float y = sign(ycc.x)*pow(abs(ycc.x)*0.5,exponent.x)*2.0;
    float3 neutral = y*float3(1.00048,0.999864,0.999446)
                   +ycc.y*float3(0.955558,-0.271545,-1.10803)
                   +ycc.z*float3(0.619549,-0.646786,1.70542);
    float3 result = 0.65*channelwise+0.35*neutral;
    float d = 0.1+a;
    float t = d == 0.0 ? (luma > 0.0 ? 1.0 : 0.0) : smooth01(sqrt(luma)/d);
    result = mix(rgb,result,t);
    result = mix(result,rgb,luma);
    result = mix(result,rgb,min(luma,1.0));
    y = dot(result,float3(0.299,0.587,0.114));
    float effect = max(max(-2.6*y*y-2.6*y+0.98,-6.25*y*y-6.25*y+0.5965),1.0);
    float3 mid = 0.5+(result-0.5)*(1.0+(1.0-softening)*abs(a)*0.1);
    result += (mid-result)*min(effect,30.0*luma2);
    return max(result,0.0)+min(rgb,0.0);
}
float3 smartSaturation(float3 rgb) {
    float vibrancy = 1.0+((u[15].x) > 0.0 ? 3.0*(u[15].x) : (u[15].x));
    if (vibrancy < 1.0) {
        float gray = sum3(rgb)*0.333333;
        return gray+(rgb-gray)*vibrancy;
    }
    float3 c = clamp(rgb,0.0,1.0);
    float gray = dot(c,float3(0.3,0.5,0.2)), y = dot(c,float3(0.4,0.2,0.1));
    float sum = sum3(rgb);
    float3 normalized = sum != 0.0 ? rgb/sum : float3(0.0);
    float skin = smooth01((normalized.r-normalized.b-0.2)/0.2);
    float damp = (1.0-4.0*y*(1.0-y))*(1.0-0.8*skin);
    if (vibrancy > 2.5) damp = min(damp+(vibrancy-2.5)/5.0,1.0);
    return rgb+(rgb-gray)*(min(vibrancy,3.0)-1.0)*damp;
}
float3 naturalSaturation(float3 rgb) {
    if ((u[16].x) < 0.0) {
        float3 c = clamp(rgb,0.0001,0.9999);
        float gray = sum3(c)*0.33333;
        float3 rgbsat = max((c-gray)/(1.0-gray),(gray-c)/gray);
        float sat = max3(rgbsat);
        float skin = min(c.r-c.g,2.0*c.g-c.b)*4.0*(1.0-rgbsat.r)/gray;
        skin = 0.15+clamp(skin,0.0,1.0)*0.7;
        float boost = (sat*(sat-1.0)+1.0)*max((u[16].x)/3.0,-0.4)*(1.0-skin);
        rgb = clamp(c+(c-gray)*boost,0.0,1.0)+rgb-c;
    }
    float3 diff = rgb-dot(rgb,float3(0.0,0.3,0.5));
    float strength = 5.0*smooth01(length(diff))*abs(2.0*(u[16].x));
    float3 c = clamp(rgb,0.0,1.0);
    strength *= c.b-c.g;
    if ((u[16].x) > 0.0) strength = max(strength,-0.35);
    if ((u[16].x) < 0.0 && strength < 0.0) {
        float gray = 1.0-min(dot(c,float3(0.5,0.7,-0.2)),1.0);
        return pow(c,float3(1.0-strength*gray))+rgb-c;
    }
    return c/(1.0+strength-c*strength)+rgb-c;
}
void run() {
    float2 uv = clamp(gl_FragCoord.xy-(u[23].x),float2(0.5),(u[22].xy)-0.5)/(u[22].xy);
    float4 sourceColor = readSource((gl_FragCoord.xy-(u[24].xy))/(u[25].xy));
    if ((bool(u[7].x))) sourceColor.rgb = srgbToLinear(sourceColor.rgb);
    float3 rgb = sourceColor.rgb;
    if ((u[17].x) != 0.0 || (u[18].x) != 0.0) rgb = whiteBalance(rgb);
    if ((u[9].x) != 0.0 || (u[11].x) > 0.0) {
        float2 light = sampleLocalMap(uv,sourceColor.rgb,false);
        if ((u[9].x) != 0.0) rgb = localLight(rgb,light,(u[9].x),false);
        if ((u[11].x) > 0.0) rgb = localLight(rgb,light,(u[11].x),true);
    }
    if ((u[13].x) != 0.0) {
        float3 c = clamp(rgb,0.0,1.0);
        float y = sum3(c)*0.333333;
        float y2 = sqrt(max(1.0-(y-1.0)*(y-1.0),0.0));
        y2 = 0.5*y2+0.5*y2*y2*(3.0-2.0*y2);
        float3 scaled = y > 0.0 ? c*y2/y : float3(0.0);
        float3 adjusted = mix(scaled,sqrt(max(1.0-(c-1.0)*(c-1.0),0.0)),0.7*sqrt(y2));
        rgb += (adjusted-c)*sqrt(y)*(u[13].x);
    }
    if ((u[8].x) != 0.0 || (u[14].x) != 0.0) {
        rgb = rgb*(u[19].xy).x-(u[19].xy).y;
    }
    if ((u[11].x) < 0.0) rgb = globalShadows(rgb);
    if ((u[10].x) != 0.0) {
        float high = (u[20].xyzw).x;
        float sat = (u[20].xyzw).y;
        float luma = clamp(sum3(rgb)*0.3333,0.0,1.0);
        float3 curve = pow(max(rgb,0.0),float3(3.0-2.0*high))+min(rgb,0.0);
        float3 channelwise = (curve-0.8)*(u[20].xyzw).z+0.8;
        float3 neutral = curve-luma+(luma-0.8)*(u[20].xyzw).w+0.8;
        rgb = mix(rgb,mix(neutral,channelwise,sat),luma*luma);
    }
    if ((u[12].x) != 0.0) {
        float3 c = clamp(rgb,0.0,1.0), root = sqrt(c);
        float mean = sqrt(sum3(c)*0.3333);
        float weight = (1.0-mean)*mean*(3.4*(u[12].x));
        float3 neutral = root+weight*(dot(root,float3(0.299,0.587,0.114))-0.5);
        float3 channelwise = root+weight*(root-0.5);
        float blend = dot(c-mean,c-mean)+0.8;
        rgb = pow(max(mix(channelwise,neutral,blend),0.0),float3(2.0))+rgb-c;
    }
    if ((u[15].x) != 0.0) rgb = smartSaturation(rgb);
    if ((u[16].x) != 0.0) rgb = naturalSaturation(rgb);
    writeColor(float4((bool(u[1].x)) ? linearToSrgb(roundToHalf(rgb)) : rgb,1.0));
}

};
kernel void paji_global_frag(texture2d<float> source [[texture(0)]],texture2d<float> auxiliary [[texture(1)]],texture2d<float> extra [[texture(2)]],texture2d<float> lightStatistics [[texture(3)]],texture2d<float,access::write> output [[texture(4)]],constant float4* u [[buffer(0)]],uint2 gid [[thread_position_in_grid]]) {
 if(gid.x>=output.get_width() || gid.y>=output.get_height()) return;
 S_global_frag shader={source,auxiliary,extra,lightStatistics,u,float4(float2(gid)+0.5f,0,1),float4(0)};
 shader.run();output.write(shader.outputColor,gid);
}

struct S_local_captured_joint_false_frag {
texture2d<float> source,auxiliary,extra,lightStatistics;
constant float4* u;float4 gl_FragCoord,outputColor;
float4 sampleNative(texture2d<float> image, float2 uv) {
    int2 size=int2(image.get_width(),image.get_height());float2 p=uv*float2(size);
    if(all(abs(fract(p)-0.5f)<float2(0.001f))) return image.read(uint2(clamp(int2(floor(p)),int2(0),size-1)));
    constexpr sampler linearSampler(coord::normalized,address::clamp_to_edge,filter::linear);
    return image.sample(linearSampler,uv);
}
float4 readSource(float2 uv) { return sampleNative(source,uv); }
float4 readAuxiliary(float2 uv) { return sampleNative(auxiliary,uv); }
float4 readExtra(float2 uv) { return sampleNative(extra,uv); }
float4 readStatistics(float2 uv) { return sampleNative(lightStatistics,uv); }
void writeColor(float4 color) { outputColor=color; }
float max3(float3 c) { return max(max(c.r, c.g), c.b); }
float sum3(float3 c) { return c.r + c.g + c.b; }
float smooth01(float t) { t = clamp(t, 0.0, 1.0); return t*t*(3.0-2.0*t); }
float3 linearToSrgb(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(1.055*pow(a, float3(0.4166667))-0.055,
                        12.92*a, 1.0-step(float3(0.0031308),a));
}
float3 srgbToLinear(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(pow((a+0.055)/1.055, float3(2.4)),
                        a/12.92, 1.0-step(float3(0.04045),a));
}
float3 roundToHalf(float3 c) { return float3(half3(c)); }
float3 sharpenCombine(float3 rgb, float4 blurs, float edge) {
    float y = blurs.r;
    float3 result = y*y + float3x3(float3(0.701428, -0.299276, -0.297756),float3(
                            -0.588161, 0.413317, -0.5857185),float3(
                            -0.113745, -0.113905, 0.884027))*rgb;
    return mix(rgb, result, edge);
}
float2 sampleLocalMap(float2 uv, float3 linearRgb, bool definitionMap) {
    if (!(bool(u[2].x))) {
        if (definitionMap) return readStatistics(uv).rr;
        return (definitionMap ? readStatistics(uv) : readAuxiliary(uv)).rg;
    }
    float gray = clamp(sum3(linearToSrgb(linearRgb))*0.3333,0.0,1.0);
    float2 p = uv*(u[3].xy)-0.5, base = floor(p), fraction = p-base;
    float2 result = float2(0.0);
    float total = 0.0;
    for (int y=0; y<2; ++y) {
        for (int x=0; x<2; ++x) {
            float2 sampleUv = (base+float2(float(x),float(y))+0.5)/(u[3].xy);
            float4 sampleValue = definitionMap ? readStatistics(sampleUv) : readAuxiliary(sampleUv);
            float weight = (x == 0 ? 1.0-fraction.x : fraction.x)
                         * (y == 0 ? 1.0-fraction.y : fraction.y)
                         * exp(-(sampleValue.b-gray)*(sampleValue.b-gray)*22.2222222222222);
            result += sampleValue.rg*weight;
            total += weight;
        }
    }
    return result/max(total,1.0e-12);
}
const bool definitionMap = 0 != 0;
void run() {
    float2 p = gl_FragCoord.xy;
    float4 center = readSource(p/(u[0].xy));
    float2 numerator = float2(0.0);
    float total = 0.0;
    for (int x=-2; x<=2; ++x) {
        for (int y=-2; y<=2; ++y) {
            float2 neighbor = p+float2(x,y)*((u[0].xy)/(u[28].xy))*(2.0/3.0);
            float gray = readAuxiliary((neighbor-(u[26].xy))/(u[27].xy)).r;
            float2 value = definitionMap ? readExtra(neighbor/(u[0].xy)).rr
                                       : readSource(neighbor/(u[0].xy)).ba;
            float weight = exp(-(gray-center.r)*(gray-center.r)*22.2222222222222
                               -float(x*x+y*y)*0.02);
            total += weight;
            numerator += weight*value;
        }
    }
    float2 mapped = !definitionMap && total < 0.001 ? center.ba : numerator/total;
    writeColor(float4(mapped,center.r,1.0));
}

};
kernel void paji_local_captured_joint_false_frag(texture2d<float> source [[texture(0)]],texture2d<float> auxiliary [[texture(1)]],texture2d<float> extra [[texture(2)]],texture2d<float> lightStatistics [[texture(3)]],texture2d<float,access::write> output [[texture(4)]],constant float4* u [[buffer(0)]],uint2 gid [[thread_position_in_grid]]) {
 if(gid.x>=output.get_width() || gid.y>=output.get_height()) return;
 S_local_captured_joint_false_frag shader={source,auxiliary,extra,lightStatistics,u,float4(float2(gid)+0.5f,0,1),float4(0)};
 shader.run();output.write(shader.outputColor,gid);
}

struct S_local_gaussian_captured_mode1_frag {
texture2d<float> source,auxiliary,extra,lightStatistics;
constant float4* u;float4 gl_FragCoord,outputColor;
float4 sampleNative(texture2d<float> image, float2 uv) {
    int2 size=int2(image.get_width(),image.get_height());float2 p=uv*float2(size);
    if(all(abs(fract(p)-0.5f)<float2(0.001f))) return image.read(uint2(clamp(int2(floor(p)),int2(0),size-1)));
    constexpr sampler linearSampler(coord::normalized,address::clamp_to_edge,filter::linear);
    return image.sample(linearSampler,uv);
}
float4 readSource(float2 uv) { return sampleNative(source,uv); }
float4 readAuxiliary(float2 uv) { return sampleNative(auxiliary,uv); }
float4 readExtra(float2 uv) { return sampleNative(extra,uv); }
float4 readStatistics(float2 uv) { return sampleNative(lightStatistics,uv); }
void writeColor(float4 color) { outputColor=color; }
float max3(float3 c) { return max(max(c.r, c.g), c.b); }
float sum3(float3 c) { return c.r + c.g + c.b; }
float smooth01(float t) { t = clamp(t, 0.0, 1.0); return t*t*(3.0-2.0*t); }
float3 linearToSrgb(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(1.055*pow(a, float3(0.4166667))-0.055,
                        12.92*a, 1.0-step(float3(0.0031308),a));
}
float3 srgbToLinear(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(pow((a+0.055)/1.055, float3(2.4)),
                        a/12.92, 1.0-step(float3(0.04045),a));
}
float3 roundToHalf(float3 c) { return float3(half3(c)); }
float3 sharpenCombine(float3 rgb, float4 blurs, float edge) {
    float y = blurs.r;
    float3 result = y*y + float3x3(float3(0.701428, -0.299276, -0.297756),float3(
                            -0.588161, 0.413317, -0.5857185),float3(
                            -0.113745, -0.113905, 0.884027))*rgb;
    return mix(rgb, result, edge);
}
float2 sampleLocalMap(float2 uv, float3 linearRgb, bool definitionMap) {
    if (!(bool(u[2].x))) {
        if (definitionMap) return readStatistics(uv).rr;
        return (definitionMap ? readStatistics(uv) : readAuxiliary(uv)).rg;
    }
    float gray = clamp(sum3(linearToSrgb(linearRgb))*0.3333,0.0,1.0);
    float2 p = uv*(u[3].xy)-0.5, base = floor(p), fraction = p-base;
    float2 result = float2(0.0);
    float total = 0.0;
    for (int y=0; y<2; ++y) {
        for (int x=0; x<2; ++x) {
            float2 sampleUv = (base+float2(float(x),float(y))+0.5)/(u[3].xy);
            float4 sampleValue = definitionMap ? readStatistics(sampleUv) : readAuxiliary(sampleUv);
            float weight = (x == 0 ? 1.0-fraction.x : fraction.x)
                         * (y == 0 ? 1.0-fraction.y : fraction.y)
                         * exp(-(sampleValue.b-gray)*(sampleValue.b-gray)*22.2222222222222);
            result += sampleValue.rg*weight;
            total += weight;
        }
    }
    return result/max(total,1.0e-12);
}
const int mode = 1;
float4 sampleAt(float2 p) { return readSource((p-(u[29].xy))/(u[5].xy)); }
void run() {
    float2 p = gl_FragCoord.xy+(u[30].xy);
    float4 result;
    if (mode == 0) {
        result = sampleAt(p);
    } else if (mode == 1) {
        result = sampleAt(p)*u[33+(0)].x;
        for (int i=1; i<10; ++i) {
            if (u[33+(i)].x != 0.0)
                result += (sampleAt(p-(u[31].xy)*float(i))+sampleAt(p+(u[31].xy)*float(i)))*u[33+(i)].x;
        }
    } else if (mode == 2 || mode == 4) {
        p *= (u[32].xy);
        if (mode == 4) {
            result = sampleAt(p)*0.249105655;
            result += (sampleAt(p-(u[31].xy)*1.95019665)+sampleAt(p+(u[31].xy)*1.95019665))*0.204995265;
            result += (sampleAt(p-(u[31].xy)*3.90137021)+sampleAt(p+(u[31].xy)*3.90137021))*0.11422973;
            result += (sampleAt(p-(u[31].xy)*5.85840079)+sampleAt(p+(u[31].xy)*5.85840079))*0.0433552031;
            result += (sampleAt(p-(u[31].xy)*7.86886245)+sampleAt(p+(u[31].xy)*7.86886245))*0.0128669748;
        } else {
            result = sampleAt(p)*0.432290834;
            result += (sampleAt(p-(u[31].xy)*1.84623909)+sampleAt(p+(u[31].xy)*1.84623909))*0.24061645;
            result += (sampleAt(p-(u[31].xy)*3.74518052)+sampleAt(p+(u[31].xy)*3.74518052))*0.0432381327;
        }
    } else {
        float2 d = p/(u[32].xy)-0.5, c = floor(d), f = d-c, t = 1.0-f;
        float2 w1 = -t*t*t/3.0+0.5*t*t+0.5*t+1.0/6.0;
        float2 w2 = 1.0-w1;
        float2 first = (-0.5*t*t*t+0.5*t*t+0.5*t+1.0/6.0)/w1+c-0.5;
        float2 second = (f*f*f/6.0)/w2+c+1.5;
        if ((u[32].xy).x == 1.0) { first.x=p.x; second.x=p.x; w1.x=1.0; w2.x=0.0; }
        if ((u[32].xy).y == 1.0) { first.y=p.y; second.y=p.y; w1.y=1.0; w2.y=0.0; }
        result = sampleAt(first)*w1.x*w1.y
               + sampleAt(float2(second.x,first.y))*w2.x*w1.y
               + sampleAt(float2(first.x,second.y))*w1.x*w2.y
               + sampleAt(second)*w2.x*w2.y;
    }
    writeColor(result);
}

};
kernel void paji_local_gaussian_captured_mode1_frag(texture2d<float> source [[texture(0)]],texture2d<float> auxiliary [[texture(1)]],texture2d<float> extra [[texture(2)]],texture2d<float> lightStatistics [[texture(3)]],texture2d<float,access::write> output [[texture(4)]],constant float4* u [[buffer(0)]],uint2 gid [[thread_position_in_grid]]) {
 if(gid.x>=output.get_width() || gid.y>=output.get_height()) return;
 S_local_gaussian_captured_mode1_frag shader={source,auxiliary,extra,lightStatistics,u,float4(float2(gid)+0.5f,0,1),float4(0)};
 shader.run();output.write(shader.outputColor,gid);
}

struct S_local_gaussian_captured_mode2_frag {
texture2d<float> source,auxiliary,extra,lightStatistics;
constant float4* u;float4 gl_FragCoord,outputColor;
float4 sampleNative(texture2d<float> image, float2 uv) {
    int2 size=int2(image.get_width(),image.get_height());float2 p=uv*float2(size);
    if(all(abs(fract(p)-0.5f)<float2(0.001f))) return image.read(uint2(clamp(int2(floor(p)),int2(0),size-1)));
    constexpr sampler linearSampler(coord::normalized,address::clamp_to_edge,filter::linear);
    return image.sample(linearSampler,uv);
}
float4 readSource(float2 uv) { return sampleNative(source,uv); }
float4 readAuxiliary(float2 uv) { return sampleNative(auxiliary,uv); }
float4 readExtra(float2 uv) { return sampleNative(extra,uv); }
float4 readStatistics(float2 uv) { return sampleNative(lightStatistics,uv); }
void writeColor(float4 color) { outputColor=color; }
float max3(float3 c) { return max(max(c.r, c.g), c.b); }
float sum3(float3 c) { return c.r + c.g + c.b; }
float smooth01(float t) { t = clamp(t, 0.0, 1.0); return t*t*(3.0-2.0*t); }
float3 linearToSrgb(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(1.055*pow(a, float3(0.4166667))-0.055,
                        12.92*a, 1.0-step(float3(0.0031308),a));
}
float3 srgbToLinear(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(pow((a+0.055)/1.055, float3(2.4)),
                        a/12.92, 1.0-step(float3(0.04045),a));
}
float3 roundToHalf(float3 c) { return float3(half3(c)); }
float3 sharpenCombine(float3 rgb, float4 blurs, float edge) {
    float y = blurs.r;
    float3 result = y*y + float3x3(float3(0.701428, -0.299276, -0.297756),float3(
                            -0.588161, 0.413317, -0.5857185),float3(
                            -0.113745, -0.113905, 0.884027))*rgb;
    return mix(rgb, result, edge);
}
float2 sampleLocalMap(float2 uv, float3 linearRgb, bool definitionMap) {
    if (!(bool(u[2].x))) {
        if (definitionMap) return readStatistics(uv).rr;
        return (definitionMap ? readStatistics(uv) : readAuxiliary(uv)).rg;
    }
    float gray = clamp(sum3(linearToSrgb(linearRgb))*0.3333,0.0,1.0);
    float2 p = uv*(u[3].xy)-0.5, base = floor(p), fraction = p-base;
    float2 result = float2(0.0);
    float total = 0.0;
    for (int y=0; y<2; ++y) {
        for (int x=0; x<2; ++x) {
            float2 sampleUv = (base+float2(float(x),float(y))+0.5)/(u[3].xy);
            float4 sampleValue = definitionMap ? readStatistics(sampleUv) : readAuxiliary(sampleUv);
            float weight = (x == 0 ? 1.0-fraction.x : fraction.x)
                         * (y == 0 ? 1.0-fraction.y : fraction.y)
                         * exp(-(sampleValue.b-gray)*(sampleValue.b-gray)*22.2222222222222);
            result += sampleValue.rg*weight;
            total += weight;
        }
    }
    return result/max(total,1.0e-12);
}
const int mode = 2;
float4 sampleAt(float2 p) { return readSource((p-(u[29].xy))/(u[5].xy)); }
void run() {
    float2 p = gl_FragCoord.xy+(u[30].xy);
    float4 result;
    if (mode == 0) {
        result = sampleAt(p);
    } else if (mode == 1) {
        result = sampleAt(p)*u[33+(0)].x;
        for (int i=1; i<10; ++i) {
            if (u[33+(i)].x != 0.0)
                result += (sampleAt(p-(u[31].xy)*float(i))+sampleAt(p+(u[31].xy)*float(i)))*u[33+(i)].x;
        }
    } else if (mode == 2 || mode == 4) {
        p *= (u[32].xy);
        if (mode == 4) {
            result = sampleAt(p)*0.249105655;
            result += (sampleAt(p-(u[31].xy)*1.95019665)+sampleAt(p+(u[31].xy)*1.95019665))*0.204995265;
            result += (sampleAt(p-(u[31].xy)*3.90137021)+sampleAt(p+(u[31].xy)*3.90137021))*0.11422973;
            result += (sampleAt(p-(u[31].xy)*5.85840079)+sampleAt(p+(u[31].xy)*5.85840079))*0.0433552031;
            result += (sampleAt(p-(u[31].xy)*7.86886245)+sampleAt(p+(u[31].xy)*7.86886245))*0.0128669748;
        } else {
            result = sampleAt(p)*0.432290834;
            result += (sampleAt(p-(u[31].xy)*1.84623909)+sampleAt(p+(u[31].xy)*1.84623909))*0.24061645;
            result += (sampleAt(p-(u[31].xy)*3.74518052)+sampleAt(p+(u[31].xy)*3.74518052))*0.0432381327;
        }
    } else {
        float2 d = p/(u[32].xy)-0.5, c = floor(d), f = d-c, t = 1.0-f;
        float2 w1 = -t*t*t/3.0+0.5*t*t+0.5*t+1.0/6.0;
        float2 w2 = 1.0-w1;
        float2 first = (-0.5*t*t*t+0.5*t*t+0.5*t+1.0/6.0)/w1+c-0.5;
        float2 second = (f*f*f/6.0)/w2+c+1.5;
        if ((u[32].xy).x == 1.0) { first.x=p.x; second.x=p.x; w1.x=1.0; w2.x=0.0; }
        if ((u[32].xy).y == 1.0) { first.y=p.y; second.y=p.y; w1.y=1.0; w2.y=0.0; }
        result = sampleAt(first)*w1.x*w1.y
               + sampleAt(float2(second.x,first.y))*w2.x*w1.y
               + sampleAt(float2(first.x,second.y))*w1.x*w2.y
               + sampleAt(second)*w2.x*w2.y;
    }
    writeColor(result);
}

};
kernel void paji_local_gaussian_captured_mode2_frag(texture2d<float> source [[texture(0)]],texture2d<float> auxiliary [[texture(1)]],texture2d<float> extra [[texture(2)]],texture2d<float> lightStatistics [[texture(3)]],texture2d<float,access::write> output [[texture(4)]],constant float4* u [[buffer(0)]],uint2 gid [[thread_position_in_grid]]) {
 if(gid.x>=output.get_width() || gid.y>=output.get_height()) return;
 S_local_gaussian_captured_mode2_frag shader={source,auxiliary,extra,lightStatistics,u,float4(float2(gid)+0.5f,0,1),float4(0)};
 shader.run();output.write(shader.outputColor,gid);
}

struct S_local_gaussian_captured_mode3_frag {
texture2d<float> source,auxiliary,extra,lightStatistics;
constant float4* u;float4 gl_FragCoord,outputColor;
float4 sampleNative(texture2d<float> image, float2 uv) {
    int2 size=int2(image.get_width(),image.get_height());float2 p=uv*float2(size);
    if(all(abs(fract(p)-0.5f)<float2(0.001f))) return image.read(uint2(clamp(int2(floor(p)),int2(0),size-1)));
    constexpr sampler linearSampler(coord::normalized,address::clamp_to_edge,filter::linear);
    return image.sample(linearSampler,uv);
}
float4 readSource(float2 uv) { return sampleNative(source,uv); }
float4 readAuxiliary(float2 uv) { return sampleNative(auxiliary,uv); }
float4 readExtra(float2 uv) { return sampleNative(extra,uv); }
float4 readStatistics(float2 uv) { return sampleNative(lightStatistics,uv); }
void writeColor(float4 color) { outputColor=color; }
float max3(float3 c) { return max(max(c.r, c.g), c.b); }
float sum3(float3 c) { return c.r + c.g + c.b; }
float smooth01(float t) { t = clamp(t, 0.0, 1.0); return t*t*(3.0-2.0*t); }
float3 linearToSrgb(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(1.055*pow(a, float3(0.4166667))-0.055,
                        12.92*a, 1.0-step(float3(0.0031308),a));
}
float3 srgbToLinear(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(pow((a+0.055)/1.055, float3(2.4)),
                        a/12.92, 1.0-step(float3(0.04045),a));
}
float3 roundToHalf(float3 c) { return float3(half3(c)); }
float3 sharpenCombine(float3 rgb, float4 blurs, float edge) {
    float y = blurs.r;
    float3 result = y*y + float3x3(float3(0.701428, -0.299276, -0.297756),float3(
                            -0.588161, 0.413317, -0.5857185),float3(
                            -0.113745, -0.113905, 0.884027))*rgb;
    return mix(rgb, result, edge);
}
float2 sampleLocalMap(float2 uv, float3 linearRgb, bool definitionMap) {
    if (!(bool(u[2].x))) {
        if (definitionMap) return readStatistics(uv).rr;
        return (definitionMap ? readStatistics(uv) : readAuxiliary(uv)).rg;
    }
    float gray = clamp(sum3(linearToSrgb(linearRgb))*0.3333,0.0,1.0);
    float2 p = uv*(u[3].xy)-0.5, base = floor(p), fraction = p-base;
    float2 result = float2(0.0);
    float total = 0.0;
    for (int y=0; y<2; ++y) {
        for (int x=0; x<2; ++x) {
            float2 sampleUv = (base+float2(float(x),float(y))+0.5)/(u[3].xy);
            float4 sampleValue = definitionMap ? readStatistics(sampleUv) : readAuxiliary(sampleUv);
            float weight = (x == 0 ? 1.0-fraction.x : fraction.x)
                         * (y == 0 ? 1.0-fraction.y : fraction.y)
                         * exp(-(sampleValue.b-gray)*(sampleValue.b-gray)*22.2222222222222);
            result += sampleValue.rg*weight;
            total += weight;
        }
    }
    return result/max(total,1.0e-12);
}
const int mode = 3;
float4 sampleAt(float2 p) { return readSource((p-(u[29].xy))/(u[5].xy)); }
void run() {
    float2 p = gl_FragCoord.xy+(u[30].xy);
    float4 result;
    if (mode == 0) {
        result = sampleAt(p);
    } else if (mode == 1) {
        result = sampleAt(p)*u[33+(0)].x;
        for (int i=1; i<10; ++i) {
            if (u[33+(i)].x != 0.0)
                result += (sampleAt(p-(u[31].xy)*float(i))+sampleAt(p+(u[31].xy)*float(i)))*u[33+(i)].x;
        }
    } else if (mode == 2 || mode == 4) {
        p *= (u[32].xy);
        if (mode == 4) {
            result = sampleAt(p)*0.249105655;
            result += (sampleAt(p-(u[31].xy)*1.95019665)+sampleAt(p+(u[31].xy)*1.95019665))*0.204995265;
            result += (sampleAt(p-(u[31].xy)*3.90137021)+sampleAt(p+(u[31].xy)*3.90137021))*0.11422973;
            result += (sampleAt(p-(u[31].xy)*5.85840079)+sampleAt(p+(u[31].xy)*5.85840079))*0.0433552031;
            result += (sampleAt(p-(u[31].xy)*7.86886245)+sampleAt(p+(u[31].xy)*7.86886245))*0.0128669748;
        } else {
            result = sampleAt(p)*0.432290834;
            result += (sampleAt(p-(u[31].xy)*1.84623909)+sampleAt(p+(u[31].xy)*1.84623909))*0.24061645;
            result += (sampleAt(p-(u[31].xy)*3.74518052)+sampleAt(p+(u[31].xy)*3.74518052))*0.0432381327;
        }
    } else {
        float2 d = p/(u[32].xy)-0.5, c = floor(d), f = d-c, t = 1.0-f;
        float2 w1 = -t*t*t/3.0+0.5*t*t+0.5*t+1.0/6.0;
        float2 w2 = 1.0-w1;
        float2 first = (-0.5*t*t*t+0.5*t*t+0.5*t+1.0/6.0)/w1+c-0.5;
        float2 second = (f*f*f/6.0)/w2+c+1.5;
        if ((u[32].xy).x == 1.0) { first.x=p.x; second.x=p.x; w1.x=1.0; w2.x=0.0; }
        if ((u[32].xy).y == 1.0) { first.y=p.y; second.y=p.y; w1.y=1.0; w2.y=0.0; }
        result = sampleAt(first)*w1.x*w1.y
               + sampleAt(float2(second.x,first.y))*w2.x*w1.y
               + sampleAt(float2(first.x,second.y))*w1.x*w2.y
               + sampleAt(second)*w2.x*w2.y;
    }
    writeColor(result);
}

};
kernel void paji_local_gaussian_captured_mode3_frag(texture2d<float> source [[texture(0)]],texture2d<float> auxiliary [[texture(1)]],texture2d<float> extra [[texture(2)]],texture2d<float> lightStatistics [[texture(3)]],texture2d<float,access::write> output [[texture(4)]],constant float4* u [[buffer(0)]],uint2 gid [[thread_position_in_grid]]) {
 if(gid.x>=output.get_width() || gid.y>=output.get_height()) return;
 S_local_gaussian_captured_mode3_frag shader={source,auxiliary,extra,lightStatistics,u,float4(float2(gid)+0.5f,0,1),float4(0)};
 shader.run();output.write(shader.outputColor,gid);
}

struct S_local_gaussian_captured_mode4_frag {
texture2d<float> source,auxiliary,extra,lightStatistics;
constant float4* u;float4 gl_FragCoord,outputColor;
float4 sampleNative(texture2d<float> image, float2 uv) {
    int2 size=int2(image.get_width(),image.get_height());float2 p=uv*float2(size);
    if(all(abs(fract(p)-0.5f)<float2(0.001f))) return image.read(uint2(clamp(int2(floor(p)),int2(0),size-1)));
    constexpr sampler linearSampler(coord::normalized,address::clamp_to_edge,filter::linear);
    return image.sample(linearSampler,uv);
}
float4 readSource(float2 uv) { return sampleNative(source,uv); }
float4 readAuxiliary(float2 uv) { return sampleNative(auxiliary,uv); }
float4 readExtra(float2 uv) { return sampleNative(extra,uv); }
float4 readStatistics(float2 uv) { return sampleNative(lightStatistics,uv); }
void writeColor(float4 color) { outputColor=color; }
float max3(float3 c) { return max(max(c.r, c.g), c.b); }
float sum3(float3 c) { return c.r + c.g + c.b; }
float smooth01(float t) { t = clamp(t, 0.0, 1.0); return t*t*(3.0-2.0*t); }
float3 linearToSrgb(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(1.055*pow(a, float3(0.4166667))-0.055,
                        12.92*a, 1.0-step(float3(0.0031308),a));
}
float3 srgbToLinear(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(pow((a+0.055)/1.055, float3(2.4)),
                        a/12.92, 1.0-step(float3(0.04045),a));
}
float3 roundToHalf(float3 c) { return float3(half3(c)); }
float3 sharpenCombine(float3 rgb, float4 blurs, float edge) {
    float y = blurs.r;
    float3 result = y*y + float3x3(float3(0.701428, -0.299276, -0.297756),float3(
                            -0.588161, 0.413317, -0.5857185),float3(
                            -0.113745, -0.113905, 0.884027))*rgb;
    return mix(rgb, result, edge);
}
float2 sampleLocalMap(float2 uv, float3 linearRgb, bool definitionMap) {
    if (!(bool(u[2].x))) {
        if (definitionMap) return readStatistics(uv).rr;
        return (definitionMap ? readStatistics(uv) : readAuxiliary(uv)).rg;
    }
    float gray = clamp(sum3(linearToSrgb(linearRgb))*0.3333,0.0,1.0);
    float2 p = uv*(u[3].xy)-0.5, base = floor(p), fraction = p-base;
    float2 result = float2(0.0);
    float total = 0.0;
    for (int y=0; y<2; ++y) {
        for (int x=0; x<2; ++x) {
            float2 sampleUv = (base+float2(float(x),float(y))+0.5)/(u[3].xy);
            float4 sampleValue = definitionMap ? readStatistics(sampleUv) : readAuxiliary(sampleUv);
            float weight = (x == 0 ? 1.0-fraction.x : fraction.x)
                         * (y == 0 ? 1.0-fraction.y : fraction.y)
                         * exp(-(sampleValue.b-gray)*(sampleValue.b-gray)*22.2222222222222);
            result += sampleValue.rg*weight;
            total += weight;
        }
    }
    return result/max(total,1.0e-12);
}
const int mode = 4;
float4 sampleAt(float2 p) { return readSource((p-(u[29].xy))/(u[5].xy)); }
void run() {
    float2 p = gl_FragCoord.xy+(u[30].xy);
    float4 result;
    if (mode == 0) {
        result = sampleAt(p);
    } else if (mode == 1) {
        result = sampleAt(p)*u[33+(0)].x;
        for (int i=1; i<10; ++i) {
            if (u[33+(i)].x != 0.0)
                result += (sampleAt(p-(u[31].xy)*float(i))+sampleAt(p+(u[31].xy)*float(i)))*u[33+(i)].x;
        }
    } else if (mode == 2 || mode == 4) {
        p *= (u[32].xy);
        if (mode == 4) {
            result = sampleAt(p)*0.249105655;
            result += (sampleAt(p-(u[31].xy)*1.95019665)+sampleAt(p+(u[31].xy)*1.95019665))*0.204995265;
            result += (sampleAt(p-(u[31].xy)*3.90137021)+sampleAt(p+(u[31].xy)*3.90137021))*0.11422973;
            result += (sampleAt(p-(u[31].xy)*5.85840079)+sampleAt(p+(u[31].xy)*5.85840079))*0.0433552031;
            result += (sampleAt(p-(u[31].xy)*7.86886245)+sampleAt(p+(u[31].xy)*7.86886245))*0.0128669748;
        } else {
            result = sampleAt(p)*0.432290834;
            result += (sampleAt(p-(u[31].xy)*1.84623909)+sampleAt(p+(u[31].xy)*1.84623909))*0.24061645;
            result += (sampleAt(p-(u[31].xy)*3.74518052)+sampleAt(p+(u[31].xy)*3.74518052))*0.0432381327;
        }
    } else {
        float2 d = p/(u[32].xy)-0.5, c = floor(d), f = d-c, t = 1.0-f;
        float2 w1 = -t*t*t/3.0+0.5*t*t+0.5*t+1.0/6.0;
        float2 w2 = 1.0-w1;
        float2 first = (-0.5*t*t*t+0.5*t*t+0.5*t+1.0/6.0)/w1+c-0.5;
        float2 second = (f*f*f/6.0)/w2+c+1.5;
        if ((u[32].xy).x == 1.0) { first.x=p.x; second.x=p.x; w1.x=1.0; w2.x=0.0; }
        if ((u[32].xy).y == 1.0) { first.y=p.y; second.y=p.y; w1.y=1.0; w2.y=0.0; }
        result = sampleAt(first)*w1.x*w1.y
               + sampleAt(float2(second.x,first.y))*w2.x*w1.y
               + sampleAt(float2(first.x,second.y))*w1.x*w2.y
               + sampleAt(second)*w2.x*w2.y;
    }
    writeColor(result);
}

};
kernel void paji_local_gaussian_captured_mode4_frag(texture2d<float> source [[texture(0)]],texture2d<float> auxiliary [[texture(1)]],texture2d<float> extra [[texture(2)]],texture2d<float> lightStatistics [[texture(3)]],texture2d<float,access::write> output [[texture(4)]],constant float4* u [[buffer(0)]],uint2 gid [[thread_position_in_grid]]) {
 if(gid.x>=output.get_width() || gid.y>=output.get_height()) return;
 S_local_gaussian_captured_mode4_frag shader={source,auxiliary,extra,lightStatistics,u,float4(float2(gid)+0.5f,0,1),float4(0)};
 shader.run();output.write(shader.outputColor,gid);
}

struct S_local_local_guide_spatial0_frag {
texture2d<float> source,auxiliary,extra,lightStatistics;
constant float4* u;float4 gl_FragCoord,outputColor;
float4 sampleNative(texture2d<float> image, float2 uv) {
    int2 size=int2(image.get_width(),image.get_height());float2 p=uv*float2(size);
    if(all(abs(fract(p)-0.5f)<float2(0.001f))) return image.read(uint2(clamp(int2(floor(p)),int2(0),size-1)));
    constexpr sampler linearSampler(coord::normalized,address::clamp_to_edge,filter::linear);
    return image.sample(linearSampler,uv);
}
float4 readSource(float2 uv) { return sampleNative(source,uv); }
float4 readAuxiliary(float2 uv) { return sampleNative(auxiliary,uv); }
float4 readExtra(float2 uv) { return sampleNative(extra,uv); }
float4 readStatistics(float2 uv) { return sampleNative(lightStatistics,uv); }
void writeColor(float4 color) { outputColor=color; }
float max3(float3 c) { return max(max(c.r, c.g), c.b); }
float sum3(float3 c) { return c.r + c.g + c.b; }
float smooth01(float t) { t = clamp(t, 0.0, 1.0); return t*t*(3.0-2.0*t); }
float3 linearToSrgb(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(1.055*pow(a, float3(0.4166667))-0.055,
                        12.92*a, 1.0-step(float3(0.0031308),a));
}
float3 srgbToLinear(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(pow((a+0.055)/1.055, float3(2.4)),
                        a/12.92, 1.0-step(float3(0.04045),a));
}
float3 roundToHalf(float3 c) { return float3(half3(c)); }
float3 sharpenCombine(float3 rgb, float4 blurs, float edge) {
    float y = blurs.r;
    float3 result = y*y + float3x3(float3(0.701428, -0.299276, -0.297756),float3(
                            -0.588161, 0.413317, -0.5857185),float3(
                            -0.113745, -0.113905, 0.884027))*rgb;
    return mix(rgb, result, edge);
}
float2 sampleLocalMap(float2 uv, float3 linearRgb, bool definitionMap) {
    if (!(bool(u[2].x))) {
        if (definitionMap) return readStatistics(uv).rr;
        return (definitionMap ? readStatistics(uv) : readAuxiliary(uv)).rg;
    }
    float gray = clamp(sum3(linearToSrgb(linearRgb))*0.3333,0.0,1.0);
    float2 p = uv*(u[3].xy)-0.5, base = floor(p), fraction = p-base;
    float2 result = float2(0.0);
    float total = 0.0;
    for (int y=0; y<2; ++y) {
        for (int x=0; x<2; ++x) {
            float2 sampleUv = (base+float2(float(x),float(y))+0.5)/(u[3].xy);
            float4 sampleValue = definitionMap ? readStatistics(sampleUv) : readAuxiliary(sampleUv);
            float weight = (x == 0 ? 1.0-fraction.x : fraction.x)
                         * (y == 0 ? 1.0-fraction.y : fraction.y)
                         * exp(-(sampleValue.b-gray)*(sampleValue.b-gray)*22.2222222222222);
            result += sampleValue.rg*weight;
            total += weight;
        }
    }
    return result/max(total,1.0e-12);
}
const int mode = 0;
float4 editedSource(float2 p) {
    p = clamp(p,float2(0.5),(u[22].xy)-0.5);
    float2 uv = (p-(u[44].xy))/(u[43].xy);
    float4 c = readSource(uv);
    if ((bool(u[7].x))) c.rgb = srgbToLinear(c.rgb);
    if ((bool(u[46].x))) {
        float2 blurUv = (p+(u[45].x))/((u[22].xy)+2.0*(u[45].x));
        float4 blurs = readAuxiliary(blurUv);
        c.rgb = sharpenCombine(c.rgb,blurs,blurs.g);
    }
    return c;
}
float3 localContrast(float3 rgb, float pivot, float scale) {
    float3 original = rgb/scale;
    float3 c = clamp(original,0.0,1.0), root = sqrt(c);
    float y = sqrt(sum3(c)*0.3333);
    float a = y*(1.0-y)*(u[47].x);
    float p = sqrt(max(pivot/scale,0.0));
    float3 channelwise = root+(root-p)*a;
    float3 neutral = root+(dot(root,float3(0.299,0.587,0.114))-p)*a;
    return (pow(max(channelwise*0.2+neutral*0.8,0.0),float3(2.0))+original-c)*scale;
}
void run() {
    float2 p = gl_FragCoord.xy/(u[0].xy)*(u[22].xy);
    float4 c = editedSource(p);
    if (mode == 0) {
        float gray = clamp(sum3(linearToSrgb(c.rgb))*0.3333,0.0,1.0);
        writeColor(float4(gray,0.0,readStatistics(p/(u[22].xy)).rg));
    } else if (mode == 1) {
        writeColor(float4(clamp(sum3(c.rgb)*0.333333,0.0,2.0)));
    } else if (mode == 2) {
        writeColor(float4((bool(u[1].x)) ? linearToSrgb(roundToHalf(c.rgb)) : c.rgb,1.0));
    } else {
        float pivot = sampleLocalMap(p/(u[22].xy),c.rgb,true).g;
        float weight = clamp((max3(c.rgb)-1.0)/0.5,0.0,1.0);
        if (weight <= 0.0) c.rgb = localContrast(c.rgb,pivot,1.0);
        else if (weight >= 1.0) c.rgb = localContrast(c.rgb,pivot,2.0);
        else c.rgb = mix(localContrast(c.rgb,pivot,1.0),localContrast(c.rgb,pivot,2.0),weight);
        writeColor(float4((bool(u[1].x)) ? linearToSrgb(roundToHalf(c.rgb)) : c.rgb,1.0));
    }
}

};
kernel void paji_local_local_guide_spatial0_frag(texture2d<float> source [[texture(0)]],texture2d<float> auxiliary [[texture(1)]],texture2d<float> extra [[texture(2)]],texture2d<float> lightStatistics [[texture(3)]],texture2d<float,access::write> output [[texture(4)]],constant float4* u [[buffer(0)]],uint2 gid [[thread_position_in_grid]]) {
 if(gid.x>=output.get_width() || gid.y>=output.get_height()) return;
 S_local_local_guide_spatial0_frag shader={source,auxiliary,extra,lightStatistics,u,float4(float2(gid)+0.5f,0,1),float4(0)};
 shader.run();output.write(shader.outputColor,gid);
}

struct S_local_stats_captured_statistics_prepare_frag {
texture2d<float> source,auxiliary,extra,lightStatistics;
constant float4* u;float4 gl_FragCoord,outputColor;
float4 sampleNative(texture2d<float> image, float2 uv) {
    int2 size=int2(image.get_width(),image.get_height());float2 p=uv*float2(size);
    if(all(abs(fract(p)-0.5f)<float2(0.001f))) return image.read(uint2(clamp(int2(floor(p)),int2(0),size-1)));
    constexpr sampler linearSampler(coord::normalized,address::clamp_to_edge,filter::linear);
    return image.sample(linearSampler,uv);
}
float4 readSource(float2 uv) { return sampleNative(source,uv); }
float4 readAuxiliary(float2 uv) { return sampleNative(auxiliary,uv); }
float4 readExtra(float2 uv) { return sampleNative(extra,uv); }
float4 readStatistics(float2 uv) { return sampleNative(lightStatistics,uv); }
void writeColor(float4 color) { outputColor=color; }
float max3(float3 c) { return max(max(c.r, c.g), c.b); }
float sum3(float3 c) { return c.r + c.g + c.b; }
float smooth01(float t) { t = clamp(t, 0.0, 1.0); return t*t*(3.0-2.0*t); }
float3 linearToSrgb(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(1.055*pow(a, float3(0.4166667))-0.055,
                        12.92*a, 1.0-step(float3(0.0031308),a));
}
float3 srgbToLinear(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(pow((a+0.055)/1.055, float3(2.4)),
                        a/12.92, 1.0-step(float3(0.04045),a));
}
float3 roundToHalf(float3 c) { return float3(half3(c)); }
float3 sharpenCombine(float3 rgb, float4 blurs, float edge) {
    float y = blurs.r;
    float3 result = y*y + float3x3(float3(0.701428, -0.299276, -0.297756),float3(
                            -0.588161, 0.413317, -0.5857185),float3(
                            -0.113745, -0.113905, 0.884027))*rgb;
    return mix(rgb, result, edge);
}
float2 sampleLocalMap(float2 uv, float3 linearRgb, bool definitionMap) {
    if (!(bool(u[2].x))) {
        if (definitionMap) return readStatistics(uv).rr;
        return (definitionMap ? readStatistics(uv) : readAuxiliary(uv)).rg;
    }
    float gray = clamp(sum3(linearToSrgb(linearRgb))*0.3333,0.0,1.0);
    float2 p = uv*(u[3].xy)-0.5, base = floor(p), fraction = p-base;
    float2 result = float2(0.0);
    float total = 0.0;
    for (int y=0; y<2; ++y) {
        for (int x=0; x<2; ++x) {
            float2 sampleUv = (base+float2(float(x),float(y))+0.5)/(u[3].xy);
            float4 sampleValue = definitionMap ? readStatistics(sampleUv) : readAuxiliary(sampleUv);
            float weight = (x == 0 ? 1.0-fraction.x : fraction.x)
                         * (y == 0 ? 1.0-fraction.y : fraction.y)
                         * exp(-(sampleValue.b-gray)*(sampleValue.b-gray)*22.2222222222222);
            result += sampleValue.rg*weight;
            total += weight;
        }
    }
    return result/max(total,1.0e-12);
}
void run() {
    float3 rgb8=floor(clamp(readSource(gl_FragCoord.xy/(u[5].xy)).rgb,0.0,1.0)*255.0+0.5);
    float bin=min(floor(sum3(rgb8)*(256.0/765.0)),255.0);
    writeColor(float4(bin/255.0,0.0,0.0,1.0));
}

};
kernel void paji_local_stats_captured_statistics_prepare_frag(texture2d<float> source [[texture(0)]],texture2d<float> auxiliary [[texture(1)]],texture2d<float> extra [[texture(2)]],texture2d<float> lightStatistics [[texture(3)]],texture2d<float,access::write> output [[texture(4)]],constant float4* u [[buffer(0)]],uint2 gid [[thread_position_in_grid]]) {
 if(gid.x>=output.get_width() || gid.y>=output.get_height()) return;
 S_local_stats_captured_statistics_prepare_frag shader={source,auxiliary,extra,lightStatistics,u,float4(float2(gid)+0.5f,0,1),float4(0)};
 shader.run();output.write(shader.outputColor,gid);
}

struct S_local_stats_captured_statistics_prepared_frag {
texture2d<float> source,auxiliary,extra,lightStatistics;
constant float4* u;float4 gl_FragCoord,outputColor;
float4 sampleNative(texture2d<float> image, float2 uv) {
    int2 size=int2(image.get_width(),image.get_height());float2 p=uv*float2(size);
    if(all(abs(fract(p)-0.5f)<float2(0.001f))) return image.read(uint2(clamp(int2(floor(p)),int2(0),size-1)));
    constexpr sampler linearSampler(coord::normalized,address::clamp_to_edge,filter::linear);
    return image.sample(linearSampler,uv);
}
float4 readSource(float2 uv) { return sampleNative(source,uv); }
float4 readAuxiliary(float2 uv) { return sampleNative(auxiliary,uv); }
float4 readExtra(float2 uv) { return sampleNative(extra,uv); }
float4 readStatistics(float2 uv) { return sampleNative(lightStatistics,uv); }
void writeColor(float4 color) { outputColor=color; }
float max3(float3 c) { return max(max(c.r, c.g), c.b); }
float sum3(float3 c) { return c.r + c.g + c.b; }
float smooth01(float t) { t = clamp(t, 0.0, 1.0); return t*t*(3.0-2.0*t); }
float3 linearToSrgb(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(1.055*pow(a, float3(0.4166667))-0.055,
                        12.92*a, 1.0-step(float3(0.0031308),a));
}
float3 srgbToLinear(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(pow((a+0.055)/1.055, float3(2.4)),
                        a/12.92, 1.0-step(float3(0.04045),a));
}
float3 roundToHalf(float3 c) { return float3(half3(c)); }
float3 sharpenCombine(float3 rgb, float4 blurs, float edge) {
    float y = blurs.r;
    float3 result = y*y + float3x3(float3(0.701428, -0.299276, -0.297756),float3(
                            -0.588161, 0.413317, -0.5857185),float3(
                            -0.113745, -0.113905, 0.884027))*rgb;
    return mix(rgb, result, edge);
}
float2 sampleLocalMap(float2 uv, float3 linearRgb, bool definitionMap) {
    if (!(bool(u[2].x))) {
        if (definitionMap) return readStatistics(uv).rr;
        return (definitionMap ? readStatistics(uv) : readAuxiliary(uv)).rg;
    }
    float gray = clamp(sum3(linearToSrgb(linearRgb))*0.3333,0.0,1.0);
    float2 p = uv*(u[3].xy)-0.5, base = floor(p), fraction = p-base;
    float2 result = float2(0.0);
    float total = 0.0;
    for (int y=0; y<2; ++y) {
        for (int x=0; x<2; ++x) {
            float2 sampleUv = (base+float2(float(x),float(y))+0.5)/(u[3].xy);
            float4 sampleValue = definitionMap ? readStatistics(sampleUv) : readAuxiliary(sampleUv);
            float weight = (x == 0 ? 1.0-fraction.x : fraction.x)
                         * (y == 0 ? 1.0-fraction.y : fraction.y)
                         * exp(-(sampleValue.b-gray)*(sampleValue.b-gray)*22.2222222222222);
            result += sampleValue.rg*weight;
            total += weight;
        }
    }
    return result/max(total,1.0e-12);
}
int statisticsBin(int2 sampleIndex, int2 start, int2 extent, int2 used) {
    int2 pixel=start+int2(floor((float2(sampleIndex)+0.5)*float2(extent)/float2(used)));
    float2 uv=float2(float(pixel.x)+0.5,(u[5].xy).y-float(pixel.y)-0.5)/(u[5].xy);
    return int(floor(readSource(uv).r*255.0+0.5));
}
void run() {
    int2 stride=int2(floor((u[5].xy)/31.0+0.5));
    int2 block=int2(int(gl_FragCoord.x),30-int(gl_FragCoord.y));
    int2 start=block*stride,extent=int2(max(min(float2(start+stride),(u[5].xy))-float2(start),float2(0.0)));
    int2 used=(int(u[48].x))>0?int2(min(float2(extent),float2(float((int(u[48].x)))))):extent;
    int count=used.x*used.y;
    int cumulative=0,medianGroup=-1,highGroup=-1,beforeMedian=0,beforeHigh=0;
    {
        int4 top0=int4(0);
        int4 top1=int4(0);
        int4 top2=int4(0);
        int4 top3=int4(0);
        for(int y=0;y<used.y;++y)for(int x=0;x<used.x;++x) {
            int value=statisticsBin(int2(x,y),start,extent,used)/16;
            top0 += int4(equal(int4(value),int4(0,1,2,3)));
            top1 += int4(equal(int4(value),int4(4,5,6,7)));
            top2 += int4(equal(int4(value),int4(8,9,10,11)));
            top3 += int4(equal(int4(value),int4(12,13,14,15)));
        }
        {int previous=cumulative;cumulative+=top0.x;
        if(medianGroup<0 && float(cumulative)>=float(count)*0.5){medianGroup=0;beforeMedian=previous;}
        if(highGroup<0 && float(cumulative)>=float(count)*0.98){highGroup=0;beforeHigh=previous;}}
        {int previous=cumulative;cumulative+=top0.y;
        if(medianGroup<0 && float(cumulative)>=float(count)*0.5){medianGroup=1;beforeMedian=previous;}
        if(highGroup<0 && float(cumulative)>=float(count)*0.98){highGroup=1;beforeHigh=previous;}}
        {int previous=cumulative;cumulative+=top0.z;
        if(medianGroup<0 && float(cumulative)>=float(count)*0.5){medianGroup=2;beforeMedian=previous;}
        if(highGroup<0 && float(cumulative)>=float(count)*0.98){highGroup=2;beforeHigh=previous;}}
        {int previous=cumulative;cumulative+=top0.w;
        if(medianGroup<0 && float(cumulative)>=float(count)*0.5){medianGroup=3;beforeMedian=previous;}
        if(highGroup<0 && float(cumulative)>=float(count)*0.98){highGroup=3;beforeHigh=previous;}}
        {int previous=cumulative;cumulative+=top1.x;
        if(medianGroup<0 && float(cumulative)>=float(count)*0.5){medianGroup=4;beforeMedian=previous;}
        if(highGroup<0 && float(cumulative)>=float(count)*0.98){highGroup=4;beforeHigh=previous;}}
        {int previous=cumulative;cumulative+=top1.y;
        if(medianGroup<0 && float(cumulative)>=float(count)*0.5){medianGroup=5;beforeMedian=previous;}
        if(highGroup<0 && float(cumulative)>=float(count)*0.98){highGroup=5;beforeHigh=previous;}}
        {int previous=cumulative;cumulative+=top1.z;
        if(medianGroup<0 && float(cumulative)>=float(count)*0.5){medianGroup=6;beforeMedian=previous;}
        if(highGroup<0 && float(cumulative)>=float(count)*0.98){highGroup=6;beforeHigh=previous;}}
        {int previous=cumulative;cumulative+=top1.w;
        if(medianGroup<0 && float(cumulative)>=float(count)*0.5){medianGroup=7;beforeMedian=previous;}
        if(highGroup<0 && float(cumulative)>=float(count)*0.98){highGroup=7;beforeHigh=previous;}}
        {int previous=cumulative;cumulative+=top2.x;
        if(medianGroup<0 && float(cumulative)>=float(count)*0.5){medianGroup=8;beforeMedian=previous;}
        if(highGroup<0 && float(cumulative)>=float(count)*0.98){highGroup=8;beforeHigh=previous;}}
        {int previous=cumulative;cumulative+=top2.y;
        if(medianGroup<0 && float(cumulative)>=float(count)*0.5){medianGroup=9;beforeMedian=previous;}
        if(highGroup<0 && float(cumulative)>=float(count)*0.98){highGroup=9;beforeHigh=previous;}}
        {int previous=cumulative;cumulative+=top2.z;
        if(medianGroup<0 && float(cumulative)>=float(count)*0.5){medianGroup=10;beforeMedian=previous;}
        if(highGroup<0 && float(cumulative)>=float(count)*0.98){highGroup=10;beforeHigh=previous;}}
        {int previous=cumulative;cumulative+=top2.w;
        if(medianGroup<0 && float(cumulative)>=float(count)*0.5){medianGroup=11;beforeMedian=previous;}
        if(highGroup<0 && float(cumulative)>=float(count)*0.98){highGroup=11;beforeHigh=previous;}}
        {int previous=cumulative;cumulative+=top3.x;
        if(medianGroup<0 && float(cumulative)>=float(count)*0.5){medianGroup=12;beforeMedian=previous;}
        if(highGroup<0 && float(cumulative)>=float(count)*0.98){highGroup=12;beforeHigh=previous;}}
        {int previous=cumulative;cumulative+=top3.y;
        if(medianGroup<0 && float(cumulative)>=float(count)*0.5){medianGroup=13;beforeMedian=previous;}
        if(highGroup<0 && float(cumulative)>=float(count)*0.98){highGroup=13;beforeHigh=previous;}}
        {int previous=cumulative;cumulative+=top3.z;
        if(medianGroup<0 && float(cumulative)>=float(count)*0.5){medianGroup=14;beforeMedian=previous;}
        if(highGroup<0 && float(cumulative)>=float(count)*0.98){highGroup=14;beforeHigh=previous;}}
        {int previous=cumulative;cumulative+=top3.w;
        if(medianGroup<0 && float(cumulative)>=float(count)*0.5){medianGroup=15;beforeMedian=previous;}
        if(highGroup<0 && float(cumulative)>=float(count)*0.98){highGroup=15;beforeHigh=previous;}}
    }
    int4 med0=int4(0),high0=int4(0);
    int4 med1=int4(0),high1=int4(0);
    int4 med2=int4(0),high2=int4(0);
    int4 med3=int4(0),high3=int4(0);
    for(int y=0;y<used.y;++y)for(int x=0;x<used.x;++x) {
        int value=statisticsBin(int2(x,y),start,extent,used);
        med0 += int4(equal(int4(value-medianGroup*16),int4(0,1,2,3)));
        high0 += int4(equal(int4(value-highGroup*16),int4(0,1,2,3)));
        med1 += int4(equal(int4(value-medianGroup*16),int4(4,5,6,7)));
        high1 += int4(equal(int4(value-highGroup*16),int4(4,5,6,7)));
        med2 += int4(equal(int4(value-medianGroup*16),int4(8,9,10,11)));
        high2 += int4(equal(int4(value-highGroup*16),int4(8,9,10,11)));
        med3 += int4(equal(int4(value-medianGroup*16),int4(12,13,14,15)));
        high3 += int4(equal(int4(value-highGroup*16),int4(12,13,14,15)));
    }
    int median=-1,high=-1;
    beforeMedian+=med0.x;beforeHigh+=high0.x;
    if(median<0 && float(beforeMedian)>=float(count)*0.5)median=medianGroup*16+0;
    if(high<0 && float(beforeHigh)>=float(count)*0.98)high=highGroup*16+0;
    beforeMedian+=med0.y;beforeHigh+=high0.y;
    if(median<0 && float(beforeMedian)>=float(count)*0.5)median=medianGroup*16+1;
    if(high<0 && float(beforeHigh)>=float(count)*0.98)high=highGroup*16+1;
    beforeMedian+=med0.z;beforeHigh+=high0.z;
    if(median<0 && float(beforeMedian)>=float(count)*0.5)median=medianGroup*16+2;
    if(high<0 && float(beforeHigh)>=float(count)*0.98)high=highGroup*16+2;
    beforeMedian+=med0.w;beforeHigh+=high0.w;
    if(median<0 && float(beforeMedian)>=float(count)*0.5)median=medianGroup*16+3;
    if(high<0 && float(beforeHigh)>=float(count)*0.98)high=highGroup*16+3;
    beforeMedian+=med1.x;beforeHigh+=high1.x;
    if(median<0 && float(beforeMedian)>=float(count)*0.5)median=medianGroup*16+4;
    if(high<0 && float(beforeHigh)>=float(count)*0.98)high=highGroup*16+4;
    beforeMedian+=med1.y;beforeHigh+=high1.y;
    if(median<0 && float(beforeMedian)>=float(count)*0.5)median=medianGroup*16+5;
    if(high<0 && float(beforeHigh)>=float(count)*0.98)high=highGroup*16+5;
    beforeMedian+=med1.z;beforeHigh+=high1.z;
    if(median<0 && float(beforeMedian)>=float(count)*0.5)median=medianGroup*16+6;
    if(high<0 && float(beforeHigh)>=float(count)*0.98)high=highGroup*16+6;
    beforeMedian+=med1.w;beforeHigh+=high1.w;
    if(median<0 && float(beforeMedian)>=float(count)*0.5)median=medianGroup*16+7;
    if(high<0 && float(beforeHigh)>=float(count)*0.98)high=highGroup*16+7;
    beforeMedian+=med2.x;beforeHigh+=high2.x;
    if(median<0 && float(beforeMedian)>=float(count)*0.5)median=medianGroup*16+8;
    if(high<0 && float(beforeHigh)>=float(count)*0.98)high=highGroup*16+8;
    beforeMedian+=med2.y;beforeHigh+=high2.y;
    if(median<0 && float(beforeMedian)>=float(count)*0.5)median=medianGroup*16+9;
    if(high<0 && float(beforeHigh)>=float(count)*0.98)high=highGroup*16+9;
    beforeMedian+=med2.z;beforeHigh+=high2.z;
    if(median<0 && float(beforeMedian)>=float(count)*0.5)median=medianGroup*16+10;
    if(high<0 && float(beforeHigh)>=float(count)*0.98)high=highGroup*16+10;
    beforeMedian+=med2.w;beforeHigh+=high2.w;
    if(median<0 && float(beforeMedian)>=float(count)*0.5)median=medianGroup*16+11;
    if(high<0 && float(beforeHigh)>=float(count)*0.98)high=highGroup*16+11;
    beforeMedian+=med3.x;beforeHigh+=high3.x;
    if(median<0 && float(beforeMedian)>=float(count)*0.5)median=medianGroup*16+12;
    if(high<0 && float(beforeHigh)>=float(count)*0.98)high=highGroup*16+12;
    beforeMedian+=med3.y;beforeHigh+=high3.y;
    if(median<0 && float(beforeMedian)>=float(count)*0.5)median=medianGroup*16+13;
    if(high<0 && float(beforeHigh)>=float(count)*0.98)high=highGroup*16+13;
    beforeMedian+=med3.z;beforeHigh+=high3.z;
    if(median<0 && float(beforeMedian)>=float(count)*0.5)median=medianGroup*16+14;
    if(high<0 && float(beforeHigh)>=float(count)*0.98)high=highGroup*16+14;
    beforeMedian+=med3.w;beforeHigh+=high3.w;
    if(median<0 && float(beforeMedian)>=float(count)*0.5)median=medianGroup*16+15;
    if(high<0 && float(beforeHigh)>=float(count)*0.98)high=highGroup*16+15;
    median=count>0?(median<1?1:median):0;high=count>0?(high<1?1:high):0;
    float red=float(median)/255.0*2.4412572474824601-1.06194690265487;
    red=floor((red+1.2)*0.29412*255.0+0.5)/255.0;
    writeColor(float4(red,float(high)/255.0,0.0,1.0));
}

};
kernel void paji_local_stats_captured_statistics_prepared_frag(texture2d<float> source [[texture(0)]],texture2d<float> auxiliary [[texture(1)]],texture2d<float> extra [[texture(2)]],texture2d<float> lightStatistics [[texture(3)]],texture2d<float,access::write> output [[texture(4)]],constant float4* u [[buffer(0)]],uint2 gid [[thread_position_in_grid]]) {
 if(gid.x>=output.get_width() || gid.y>=output.get_height()) return;
 S_local_stats_captured_statistics_prepared_frag shader={source,auxiliary,extra,lightStatistics,u,float4(float2(gid)+0.5f,0,1),float4(0)};
 shader.run();output.write(shader.outputColor,gid);
}

struct S_spatial_gaussian_mode1_point_frag {
texture2d<float> source,auxiliary,extra,lightStatistics;
constant float4* u;float4 gl_FragCoord,outputColor;
float4 sampleNative(texture2d<float> image, float2 uv) {
    int2 size=int2(image.get_width(),image.get_height());float2 p=uv*float2(size);
    return image.read(uint2(clamp(int2(floor(p)),int2(0),size-1)));
    constexpr sampler linearSampler(coord::normalized,address::clamp_to_edge,filter::linear);
    return image.sample(linearSampler,uv);
}
float4 readSource(float2 uv) { return sampleNative(source,uv); }
float4 readAuxiliary(float2 uv) { return sampleNative(auxiliary,uv); }
float4 readExtra(float2 uv) { return sampleNative(extra,uv); }
float4 readStatistics(float2 uv) { return sampleNative(lightStatistics,uv); }
void writeColor(float4 color) { outputColor=color; }
float max3(float3 c) { return max(max(c.r, c.g), c.b); }
float sum3(float3 c) { return c.r + c.g + c.b; }
float smooth01(float t) { t = clamp(t, 0.0, 1.0); return t*t*(3.0-2.0*t); }
float3 linearToSrgb(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(1.055*pow(a, float3(0.4166667))-0.055,
                        12.92*a, 1.0-step(float3(0.0031308),a));
}
float3 srgbToLinear(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(pow((a+0.055)/1.055, float3(2.4)),
                        a/12.92, 1.0-step(float3(0.04045),a));
}
float3 roundToHalf(float3 c) { return float3(half3(c)); }
float3 sharpenCombine(float3 rgb, float4 blurs, float edge) {
    float y = blurs.r;
    float3 result = y*y + float3x3(float3(0.701428, -0.299276, -0.297756),float3(
                            -0.588161, 0.413317, -0.5857185),float3(
                            -0.113745, -0.113905, 0.884027))*rgb;
    return mix(rgb, result, edge);
}
float2 sampleLocalMap(float2 uv, float3 linearRgb, bool definitionMap) {
    if (!(bool(u[2].x))) {
        if (definitionMap) return readStatistics(uv).rr;
        return (definitionMap ? readStatistics(uv) : readAuxiliary(uv)).rg;
    }
    float gray = clamp(sum3(linearToSrgb(linearRgb))*0.3333,0.0,1.0);
    float2 p = uv*(u[3].xy)-0.5, base = floor(p), fraction = p-base;
    float2 result = float2(0.0);
    float total = 0.0;
    for (int y=0; y<2; ++y) {
        for (int x=0; x<2; ++x) {
            float2 sampleUv = (base+float2(float(x),float(y))+0.5)/(u[3].xy);
            float4 sampleValue = definitionMap ? readStatistics(sampleUv) : readAuxiliary(sampleUv);
            float weight = (x == 0 ? 1.0-fraction.x : fraction.x)
                         * (y == 0 ? 1.0-fraction.y : fraction.y)
                         * exp(-(sampleValue.b-gray)*(sampleValue.b-gray)*22.2222222222222);
            result += sampleValue.rg*weight;
            total += weight;
        }
    }
    return result/max(total,1.0e-12);
}
const int mode = 1;
float4 sampleAt(float2 p) { return readSource((p-(u[29].xy))/(u[5].xy)); }
void run() {
    float2 p = gl_FragCoord.xy+(u[30].xy);
    float4 result;
    if (mode == 0) {
        result = sampleAt(p);
    } else if (mode == 1) {
        result = sampleAt(p)*u[33+(0)].x;
        for (int i=1; i<10; ++i) {
            if (u[33+(i)].x != 0.0)
                result += (sampleAt(p-(u[31].xy)*float(i))+sampleAt(p+(u[31].xy)*float(i)))*u[33+(i)].x;
        }
    } else if (mode == 2 || mode == 4) {
        p *= (u[32].xy);
        if (mode == 4) {
            result = sampleAt(p)*0.249105655;
            result += (sampleAt(p-(u[31].xy)*1.95019665)+sampleAt(p+(u[31].xy)*1.95019665))*0.204995265;
            result += (sampleAt(p-(u[31].xy)*3.90137021)+sampleAt(p+(u[31].xy)*3.90137021))*0.11422973;
            result += (sampleAt(p-(u[31].xy)*5.85840079)+sampleAt(p+(u[31].xy)*5.85840079))*0.0433552031;
            result += (sampleAt(p-(u[31].xy)*7.86886245)+sampleAt(p+(u[31].xy)*7.86886245))*0.0128669748;
        } else {
            result = sampleAt(p)*0.432290834;
            result += (sampleAt(p-(u[31].xy)*1.84623909)+sampleAt(p+(u[31].xy)*1.84623909))*0.24061645;
            result += (sampleAt(p-(u[31].xy)*3.74518052)+sampleAt(p+(u[31].xy)*3.74518052))*0.0432381327;
        }
    } else {
        float2 d = p/(u[32].xy)-0.5, c = floor(d), f = d-c, t = 1.0-f;
        float2 w1 = -t*t*t/3.0+0.5*t*t+0.5*t+1.0/6.0;
        float2 w2 = 1.0-w1;
        float2 first = (-0.5*t*t*t+0.5*t*t+0.5*t+1.0/6.0)/w1+c-0.5;
        float2 second = (f*f*f/6.0)/w2+c+1.5;
        if ((u[32].xy).x == 1.0) { first.x=p.x; second.x=p.x; w1.x=1.0; w2.x=0.0; }
        if ((u[32].xy).y == 1.0) { first.y=p.y; second.y=p.y; w1.y=1.0; w2.y=0.0; }
        result = sampleAt(first)*w1.x*w1.y
               + sampleAt(float2(second.x,first.y))*w2.x*w1.y
               + sampleAt(float2(first.x,second.y))*w1.x*w2.y
               + sampleAt(second)*w2.x*w2.y;
    }
    writeColor(result);
}

};
kernel void paji_spatial_gaussian_mode1_point_frag(texture2d<float> source [[texture(0)]],texture2d<float> auxiliary [[texture(1)]],texture2d<float> extra [[texture(2)]],texture2d<float> lightStatistics [[texture(3)]],texture2d<float,access::write> output [[texture(4)]],constant float4* u [[buffer(0)]],uint2 gid [[thread_position_in_grid]]) {
 if(gid.x>=output.get_width() || gid.y>=output.get_height()) return;
 S_spatial_gaussian_mode1_point_frag shader={source,auxiliary,extra,lightStatistics,u,float4(float2(gid)+0.5f,0,1),float4(0)};
 shader.run();output.write(shader.outputColor,gid);
}

struct S_spatial_joint_definition_frag {
texture2d<float> source,auxiliary,extra,lightStatistics;
constant float4* u;float4 gl_FragCoord,outputColor;
float4 sampleNative(texture2d<float> image, float2 uv) {
    int2 size=int2(image.get_width(),image.get_height());float2 p=uv*float2(size);
    if(all(abs(fract(p)-0.5f)<float2(0.001f))) return image.read(uint2(clamp(int2(floor(p)),int2(0),size-1)));
    constexpr sampler linearSampler(coord::normalized,address::clamp_to_edge,filter::linear);
    return image.sample(linearSampler,uv);
}
float4 readSource(float2 uv) { return sampleNative(source,uv); }
float4 readAuxiliary(float2 uv) { return sampleNative(auxiliary,uv); }
float4 readExtra(float2 uv) { return sampleNative(extra,uv); }
float4 readStatistics(float2 uv) { return sampleNative(lightStatistics,uv); }
void writeColor(float4 color) { outputColor=color; }
float max3(float3 c) { return max(max(c.r, c.g), c.b); }
float sum3(float3 c) { return c.r + c.g + c.b; }
float smooth01(float t) { t = clamp(t, 0.0, 1.0); return t*t*(3.0-2.0*t); }
float3 linearToSrgb(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(1.055*pow(a, float3(0.4166667))-0.055,
                        12.92*a, 1.0-step(float3(0.0031308),a));
}
float3 srgbToLinear(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(pow((a+0.055)/1.055, float3(2.4)),
                        a/12.92, 1.0-step(float3(0.04045),a));
}
float3 roundToHalf(float3 c) { return float3(half3(c)); }
float3 sharpenCombine(float3 rgb, float4 blurs, float edge) {
    float y = blurs.r;
    float3 result = y*y + float3x3(float3(0.701428, -0.299276, -0.297756),float3(
                            -0.588161, 0.413317, -0.5857185),float3(
                            -0.113745, -0.113905, 0.884027))*rgb;
    return mix(rgb, result, edge);
}
float2 sampleLocalMap(float2 uv, float3 linearRgb, bool definitionMap) {
    if (!(bool(u[2].x))) {
        if (definitionMap) return readStatistics(uv).rr;
        return (definitionMap ? readStatistics(uv) : readAuxiliary(uv)).rg;
    }
    float gray = clamp(sum3(linearToSrgb(linearRgb))*0.3333,0.0,1.0);
    float2 p = uv*(u[3].xy)-0.5, base = floor(p), fraction = p-base;
    float2 result = float2(0.0);
    float total = 0.0;
    for (int y=0; y<2; ++y) {
        for (int x=0; x<2; ++x) {
            float2 sampleUv = (base+float2(float(x),float(y))+0.5)/(u[3].xy);
            float4 sampleValue = definitionMap ? readStatistics(sampleUv) : readAuxiliary(sampleUv);
            float weight = (x == 0 ? 1.0-fraction.x : fraction.x)
                         * (y == 0 ? 1.0-fraction.y : fraction.y)
                         * exp(-(sampleValue.b-gray)*(sampleValue.b-gray)*22.2222222222222);
            result += sampleValue.rg*weight;
            total += weight;
        }
    }
    return result/max(total,1.0e-12);
}
const bool definitionMap = 1 != 0;
void run() {
    float2 p = gl_FragCoord.xy;
    float4 center = readSource(p/(u[0].xy));
    float2 numerator = float2(0.0);
    float total = 0.0;
    for (int x=-2; x<=2; ++x) {
        for (int y=-2; y<=2; ++y) {
            float2 neighbor = p+float2(x,y)*((u[0].xy)/(u[28].xy))*(2.0/3.0);
            float gray = readAuxiliary((neighbor-(u[26].xy))/(u[27].xy)).r;
            float2 value = definitionMap ? readExtra(neighbor/(u[0].xy)).rr
                                       : readSource(neighbor/(u[0].xy)).ba;
            float weight = exp(-(gray-center.r)*(gray-center.r)*22.2222222222222
                               -float(x*x+y*y)*0.02);
            total += weight;
            numerator += weight*value;
        }
    }
    float2 mapped = !definitionMap && total < 0.001 ? center.ba : numerator/total;
    writeColor(float4(mapped,center.r,1.0));
}

};
kernel void paji_spatial_joint_definition_frag(texture2d<float> source [[texture(0)]],texture2d<float> auxiliary [[texture(1)]],texture2d<float> extra [[texture(2)]],texture2d<float> lightStatistics [[texture(3)]],texture2d<float,access::write> output [[texture(4)]],constant float4* u [[buffer(0)]],uint2 gid [[thread_position_in_grid]]) {
 if(gid.x>=output.get_width() || gid.y>=output.get_height()) return;
 S_spatial_joint_definition_frag shader={source,auxiliary,extra,lightStatistics,u,float4(float2(gid)+0.5f,0,1),float4(0)};
 shader.run();output.write(shader.outputColor,gid);
}

struct S_spatial_sharpen_mode0_frag {
texture2d<float> source,auxiliary,extra,lightStatistics;
constant float4* u;float4 gl_FragCoord,outputColor;
float4 sampleNative(texture2d<float> image, float2 uv) {
    int2 size=int2(image.get_width(),image.get_height());float2 p=uv*float2(size);
    if(all(abs(fract(p)-0.5f)<float2(0.001f))) return image.read(uint2(clamp(int2(floor(p)),int2(0),size-1)));
    constexpr sampler linearSampler(coord::normalized,address::clamp_to_edge,filter::linear);
    return image.sample(linearSampler,uv);
}
float4 readSource(float2 uv) { return sampleNative(source,uv); }
float4 readAuxiliary(float2 uv) { return sampleNative(auxiliary,uv); }
float4 readExtra(float2 uv) { return sampleNative(extra,uv); }
float4 readStatistics(float2 uv) { return sampleNative(lightStatistics,uv); }
void writeColor(float4 color) { outputColor=color; }
float max3(float3 c) { return max(max(c.r, c.g), c.b); }
float sum3(float3 c) { return c.r + c.g + c.b; }
float smooth01(float t) { t = clamp(t, 0.0, 1.0); return t*t*(3.0-2.0*t); }
float3 linearToSrgb(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(1.055*pow(a, float3(0.4166667))-0.055,
                        12.92*a, 1.0-step(float3(0.0031308),a));
}
float3 srgbToLinear(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(pow((a+0.055)/1.055, float3(2.4)),
                        a/12.92, 1.0-step(float3(0.04045),a));
}
float3 roundToHalf(float3 c) { return float3(half3(c)); }
float3 sharpenCombine(float3 rgb, float4 blurs, float edge) {
    float y = blurs.r;
    float3 result = y*y + float3x3(float3(0.701428, -0.299276, -0.297756),float3(
                            -0.588161, 0.413317, -0.5857185),float3(
                            -0.113745, -0.113905, 0.884027))*rgb;
    return mix(rgb, result, edge);
}
float2 sampleLocalMap(float2 uv, float3 linearRgb, bool definitionMap) {
    if (!(bool(u[2].x))) {
        if (definitionMap) return readStatistics(uv).rr;
        return (definitionMap ? readStatistics(uv) : readAuxiliary(uv)).rg;
    }
    float gray = clamp(sum3(linearToSrgb(linearRgb))*0.3333,0.0,1.0);
    float2 p = uv*(u[3].xy)-0.5, base = floor(p), fraction = p-base;
    float2 result = float2(0.0);
    float total = 0.0;
    for (int y=0; y<2; ++y) {
        for (int x=0; x<2; ++x) {
            float2 sampleUv = (base+float2(float(x),float(y))+0.5)/(u[3].xy);
            float4 sampleValue = definitionMap ? readStatistics(sampleUv) : readAuxiliary(sampleUv);
            float weight = (x == 0 ? 1.0-fraction.x : fraction.x)
                         * (y == 0 ? 1.0-fraction.y : fraction.y)
                         * exp(-(sampleValue.b-gray)*(sampleValue.b-gray)*22.2222222222222);
            result += sampleValue.rg*weight;
            total += weight;
        }
    }
    return result/max(total,1.0e-12);
}
const int mode = 0;
void run() {
    float2 uv = gl_FragCoord.xy/(u[0].xy);
    float2 sourceSize = (u[0].xy);
    if (mode == 0) {
        sourceSize = (u[52].xy);
        uv = (gl_FragCoord.xy+(u[50].xy))/sourceSize;
    }
    if (mode == 3) {
        sourceSize = (u[52].xy);
        uv = gl_FragCoord.xy/sourceSize;
    }
    float4 c = mode == 3 ? readAuxiliary(uv) : readSource(uv);
    if (mode == 0) {
        writeColor(float4(sqrt(max(dot(c.rgb,float3(0.299,0.587,0.114)),0.0))));
    } else if (mode == 1) {
        float y = readSource(uv-(u[31].xy)*(u[49].x)/(u[0].xy))[(int(u[54].x))]*0.25
                 +c[(int(u[54].x))]*0.5
                 +readSource(uv+(u[31].xy)*(u[49].x)/(u[0].xy))[(int(u[54].x))]*0.25;
        c[(int(u[55].x))] = y;
        writeColor(c);
    } else {
        float3 center = sqrt(max(c.rgb,0.0));
        float2 diagonalUv = uv+float2(1.0,1.0)*(u[49].x)/sourceSize;
        float2 upUv = uv+float2(0.0,1.0)*(u[49].x)/sourceSize;
        float2 rightUv = uv+float2(1.0,0.0)*(u[49].x)/sourceSize;
        float3 diagonal = sqrt(max(readAuxiliary(diagonalUv).rgb,0.0));
        float3 up = sqrt(max(readAuxiliary(upUv).rgb,0.0));
        float3 right = sqrt(max(readAuxiliary(rightUv).rgb,0.0));
        float3 a = center-diagonal, b = up-right;
        float edge = min(max3((a*a+b*b)*316227.766016838),1.0);
        float4 blurs = readSource((gl_FragCoord.xy-(u[50].xy))/(u[51].xy));
        float y = blurs.r+dot(float3(blurs.r)-blurs.gba,(u[53].xyz));
        writeColor(float4(y,edge,0.0,1.0));
    }
}

};
kernel void paji_spatial_sharpen_mode0_frag(texture2d<float> source [[texture(0)]],texture2d<float> auxiliary [[texture(1)]],texture2d<float> extra [[texture(2)]],texture2d<float> lightStatistics [[texture(3)]],texture2d<float,access::write> output [[texture(4)]],constant float4* u [[buffer(0)]],uint2 gid [[thread_position_in_grid]]) {
 if(gid.x>=output.get_width() || gid.y>=output.get_height()) return;
 S_spatial_sharpen_mode0_frag shader={source,auxiliary,extra,lightStatistics,u,float4(float2(gid)+0.5f,0,1),float4(0)};
 shader.run();output.write(shader.outputColor,gid);
}

struct S_spatial_sharpen_mode1_frag {
texture2d<float> source,auxiliary,extra,lightStatistics;
constant float4* u;float4 gl_FragCoord,outputColor;
float4 sampleNative(texture2d<float> image, float2 uv) {
    int2 size=int2(image.get_width(),image.get_height());float2 p=uv*float2(size);
    if(all(abs(fract(p)-0.5f)<float2(0.001f))) return image.read(uint2(clamp(int2(floor(p)),int2(0),size-1)));
    constexpr sampler linearSampler(coord::normalized,address::clamp_to_edge,filter::linear);
    return image.sample(linearSampler,uv);
}
float4 readSource(float2 uv) { return sampleNative(source,uv); }
float4 readAuxiliary(float2 uv) { return sampleNative(auxiliary,uv); }
float4 readExtra(float2 uv) { return sampleNative(extra,uv); }
float4 readStatistics(float2 uv) { return sampleNative(lightStatistics,uv); }
void writeColor(float4 color) { outputColor=color; }
float max3(float3 c) { return max(max(c.r, c.g), c.b); }
float sum3(float3 c) { return c.r + c.g + c.b; }
float smooth01(float t) { t = clamp(t, 0.0, 1.0); return t*t*(3.0-2.0*t); }
float3 linearToSrgb(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(1.055*pow(a, float3(0.4166667))-0.055,
                        12.92*a, 1.0-step(float3(0.0031308),a));
}
float3 srgbToLinear(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(pow((a+0.055)/1.055, float3(2.4)),
                        a/12.92, 1.0-step(float3(0.04045),a));
}
float3 roundToHalf(float3 c) { return float3(half3(c)); }
float3 sharpenCombine(float3 rgb, float4 blurs, float edge) {
    float y = blurs.r;
    float3 result = y*y + float3x3(float3(0.701428, -0.299276, -0.297756),float3(
                            -0.588161, 0.413317, -0.5857185),float3(
                            -0.113745, -0.113905, 0.884027))*rgb;
    return mix(rgb, result, edge);
}
float2 sampleLocalMap(float2 uv, float3 linearRgb, bool definitionMap) {
    if (!(bool(u[2].x))) {
        if (definitionMap) return readStatistics(uv).rr;
        return (definitionMap ? readStatistics(uv) : readAuxiliary(uv)).rg;
    }
    float gray = clamp(sum3(linearToSrgb(linearRgb))*0.3333,0.0,1.0);
    float2 p = uv*(u[3].xy)-0.5, base = floor(p), fraction = p-base;
    float2 result = float2(0.0);
    float total = 0.0;
    for (int y=0; y<2; ++y) {
        for (int x=0; x<2; ++x) {
            float2 sampleUv = (base+float2(float(x),float(y))+0.5)/(u[3].xy);
            float4 sampleValue = definitionMap ? readStatistics(sampleUv) : readAuxiliary(sampleUv);
            float weight = (x == 0 ? 1.0-fraction.x : fraction.x)
                         * (y == 0 ? 1.0-fraction.y : fraction.y)
                         * exp(-(sampleValue.b-gray)*(sampleValue.b-gray)*22.2222222222222);
            result += sampleValue.rg*weight;
            total += weight;
        }
    }
    return result/max(total,1.0e-12);
}
const int mode = 1;
void run() {
    float2 uv = gl_FragCoord.xy/(u[0].xy);
    float2 sourceSize = (u[0].xy);
    if (mode == 0) {
        sourceSize = (u[52].xy);
        uv = (gl_FragCoord.xy+(u[50].xy))/sourceSize;
    }
    if (mode == 3) {
        sourceSize = (u[52].xy);
        uv = gl_FragCoord.xy/sourceSize;
    }
    float4 c = mode == 3 ? readAuxiliary(uv) : readSource(uv);
    if (mode == 0) {
        writeColor(float4(sqrt(max(dot(c.rgb,float3(0.299,0.587,0.114)),0.0))));
    } else if (mode == 1) {
        float y = readSource(uv-(u[31].xy)*(u[49].x)/(u[0].xy))[(int(u[54].x))]*0.25
                 +c[(int(u[54].x))]*0.5
                 +readSource(uv+(u[31].xy)*(u[49].x)/(u[0].xy))[(int(u[54].x))]*0.25;
        c[(int(u[55].x))] = y;
        writeColor(c);
    } else {
        float3 center = sqrt(max(c.rgb,0.0));
        float2 diagonalUv = uv+float2(1.0,1.0)*(u[49].x)/sourceSize;
        float2 upUv = uv+float2(0.0,1.0)*(u[49].x)/sourceSize;
        float2 rightUv = uv+float2(1.0,0.0)*(u[49].x)/sourceSize;
        float3 diagonal = sqrt(max(readAuxiliary(diagonalUv).rgb,0.0));
        float3 up = sqrt(max(readAuxiliary(upUv).rgb,0.0));
        float3 right = sqrt(max(readAuxiliary(rightUv).rgb,0.0));
        float3 a = center-diagonal, b = up-right;
        float edge = min(max3((a*a+b*b)*316227.766016838),1.0);
        float4 blurs = readSource((gl_FragCoord.xy-(u[50].xy))/(u[51].xy));
        float y = blurs.r+dot(float3(blurs.r)-blurs.gba,(u[53].xyz));
        writeColor(float4(y,edge,0.0,1.0));
    }
}

};
kernel void paji_spatial_sharpen_mode1_frag(texture2d<float> source [[texture(0)]],texture2d<float> auxiliary [[texture(1)]],texture2d<float> extra [[texture(2)]],texture2d<float> lightStatistics [[texture(3)]],texture2d<float,access::write> output [[texture(4)]],constant float4* u [[buffer(0)]],uint2 gid [[thread_position_in_grid]]) {
 if(gid.x>=output.get_width() || gid.y>=output.get_height()) return;
 S_spatial_sharpen_mode1_frag shader={source,auxiliary,extra,lightStatistics,u,float4(float2(gid)+0.5f,0,1),float4(0)};
 shader.run();output.write(shader.outputColor,gid);
}

struct S_spatial_sharpen_mode3_frag {
texture2d<float> source,auxiliary,extra,lightStatistics;
constant float4* u;float4 gl_FragCoord,outputColor;
float4 sampleNative(texture2d<float> image, float2 uv) {
    int2 size=int2(image.get_width(),image.get_height());float2 p=uv*float2(size);
    if(all(abs(fract(p)-0.5f)<float2(0.001f))) return image.read(uint2(clamp(int2(floor(p)),int2(0),size-1)));
    constexpr sampler linearSampler(coord::normalized,address::clamp_to_edge,filter::linear);
    return image.sample(linearSampler,uv);
}
float4 readSource(float2 uv) { return sampleNative(source,uv); }
float4 readAuxiliary(float2 uv) { return sampleNative(auxiliary,uv); }
float4 readExtra(float2 uv) { return sampleNative(extra,uv); }
float4 readStatistics(float2 uv) { return sampleNative(lightStatistics,uv); }
void writeColor(float4 color) { outputColor=color; }
float max3(float3 c) { return max(max(c.r, c.g), c.b); }
float sum3(float3 c) { return c.r + c.g + c.b; }
float smooth01(float t) { t = clamp(t, 0.0, 1.0); return t*t*(3.0-2.0*t); }
float3 linearToSrgb(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(1.055*pow(a, float3(0.4166667))-0.055,
                        12.92*a, 1.0-step(float3(0.0031308),a));
}
float3 srgbToLinear(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(pow((a+0.055)/1.055, float3(2.4)),
                        a/12.92, 1.0-step(float3(0.04045),a));
}
float3 roundToHalf(float3 c) { return float3(half3(c)); }
float3 sharpenCombine(float3 rgb, float4 blurs, float edge) {
    float y = blurs.r;
    float3 result = y*y + float3x3(float3(0.701428, -0.299276, -0.297756),float3(
                            -0.588161, 0.413317, -0.5857185),float3(
                            -0.113745, -0.113905, 0.884027))*rgb;
    return mix(rgb, result, edge);
}
float2 sampleLocalMap(float2 uv, float3 linearRgb, bool definitionMap) {
    if (!(bool(u[2].x))) {
        if (definitionMap) return readStatistics(uv).rr;
        return (definitionMap ? readStatistics(uv) : readAuxiliary(uv)).rg;
    }
    float gray = clamp(sum3(linearToSrgb(linearRgb))*0.3333,0.0,1.0);
    float2 p = uv*(u[3].xy)-0.5, base = floor(p), fraction = p-base;
    float2 result = float2(0.0);
    float total = 0.0;
    for (int y=0; y<2; ++y) {
        for (int x=0; x<2; ++x) {
            float2 sampleUv = (base+float2(float(x),float(y))+0.5)/(u[3].xy);
            float4 sampleValue = definitionMap ? readStatistics(sampleUv) : readAuxiliary(sampleUv);
            float weight = (x == 0 ? 1.0-fraction.x : fraction.x)
                         * (y == 0 ? 1.0-fraction.y : fraction.y)
                         * exp(-(sampleValue.b-gray)*(sampleValue.b-gray)*22.2222222222222);
            result += sampleValue.rg*weight;
            total += weight;
        }
    }
    return result/max(total,1.0e-12);
}
const int mode = 3;
void run() {
    float2 uv = gl_FragCoord.xy/(u[0].xy);
    float2 sourceSize = (u[0].xy);
    if (mode == 0) {
        sourceSize = (u[52].xy);
        uv = (gl_FragCoord.xy+(u[50].xy))/sourceSize;
    }
    if (mode == 3) {
        sourceSize = (u[52].xy);
        uv = gl_FragCoord.xy/sourceSize;
    }
    float4 c = mode == 3 ? readAuxiliary(uv) : readSource(uv);
    if (mode == 0) {
        writeColor(float4(sqrt(max(dot(c.rgb,float3(0.299,0.587,0.114)),0.0))));
    } else if (mode == 1) {
        float y = readSource(uv-(u[31].xy)*(u[49].x)/(u[0].xy))[(int(u[54].x))]*0.25
                 +c[(int(u[54].x))]*0.5
                 +readSource(uv+(u[31].xy)*(u[49].x)/(u[0].xy))[(int(u[54].x))]*0.25;
        c[(int(u[55].x))] = y;
        writeColor(c);
    } else {
        float3 center = sqrt(max(c.rgb,0.0));
        float2 diagonalUv = uv+float2(1.0,1.0)*(u[49].x)/sourceSize;
        float2 upUv = uv+float2(0.0,1.0)*(u[49].x)/sourceSize;
        float2 rightUv = uv+float2(1.0,0.0)*(u[49].x)/sourceSize;
        float3 diagonal = sqrt(max(readAuxiliary(diagonalUv).rgb,0.0));
        float3 up = sqrt(max(readAuxiliary(upUv).rgb,0.0));
        float3 right = sqrt(max(readAuxiliary(rightUv).rgb,0.0));
        float3 a = center-diagonal, b = up-right;
        float edge = min(max3((a*a+b*b)*316227.766016838),1.0);
        float4 blurs = readSource((gl_FragCoord.xy-(u[50].xy))/(u[51].xy));
        float y = blurs.r+dot(float3(blurs.r)-blurs.gba,(u[53].xyz));
        writeColor(float4(y,edge,0.0,1.0));
    }
}

};
kernel void paji_spatial_sharpen_mode3_frag(texture2d<float> source [[texture(0)]],texture2d<float> auxiliary [[texture(1)]],texture2d<float> extra [[texture(2)]],texture2d<float> lightStatistics [[texture(3)]],texture2d<float,access::write> output [[texture(4)]],constant float4* u [[buffer(0)]],uint2 gid [[thread_position_in_grid]]) {
 if(gid.x>=output.get_width() || gid.y>=output.get_height()) return;
 S_spatial_sharpen_mode3_frag shader={source,auxiliary,extra,lightStatistics,u,float4(float2(gid)+0.5f,0,1),float4(0)};
 shader.run();output.write(shader.outputColor,gid);
}

struct S_spatial_spatial_mode0_point_frag {
texture2d<float> source,auxiliary,extra,lightStatistics;
constant float4* u;float4 gl_FragCoord,outputColor;
float4 sampleNative(texture2d<float> image, float2 uv) {
    int2 size=int2(image.get_width(),image.get_height());float2 p=uv*float2(size);
    return image.read(uint2(clamp(int2(floor(p)),int2(0),size-1)));
    constexpr sampler linearSampler(coord::normalized,address::clamp_to_edge,filter::linear);
    return image.sample(linearSampler,uv);
}
float4 readSource(float2 uv) { return sampleNative(source,uv); }
float4 readAuxiliary(float2 uv) { return sampleNative(auxiliary,uv); }
float4 readExtra(float2 uv) { return sampleNative(extra,uv); }
float4 readStatistics(float2 uv) { return sampleNative(lightStatistics,uv); }
void writeColor(float4 color) { outputColor=color; }
float max3(float3 c) { return max(max(c.r, c.g), c.b); }
float sum3(float3 c) { return c.r + c.g + c.b; }
float smooth01(float t) { t = clamp(t, 0.0, 1.0); return t*t*(3.0-2.0*t); }
float3 linearToSrgb(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(1.055*pow(a, float3(0.4166667))-0.055,
                        12.92*a, 1.0-step(float3(0.0031308),a));
}
float3 srgbToLinear(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(pow((a+0.055)/1.055, float3(2.4)),
                        a/12.92, 1.0-step(float3(0.04045),a));
}
float3 roundToHalf(float3 c) { return float3(half3(c)); }
float3 sharpenCombine(float3 rgb, float4 blurs, float edge) {
    float y = blurs.r;
    float3 result = y*y + float3x3(float3(0.701428, -0.299276, -0.297756),float3(
                            -0.588161, 0.413317, -0.5857185),float3(
                            -0.113745, -0.113905, 0.884027))*rgb;
    return mix(rgb, result, edge);
}
float2 sampleLocalMap(float2 uv, float3 linearRgb, bool definitionMap) {
    if (!(bool(u[2].x))) {
        if (definitionMap) return readStatistics(uv).rr;
        return (definitionMap ? readStatistics(uv) : readAuxiliary(uv)).rg;
    }
    float gray = clamp(sum3(linearToSrgb(linearRgb))*0.3333,0.0,1.0);
    float2 p = uv*(u[3].xy)-0.5, base = floor(p), fraction = p-base;
    float2 result = float2(0.0);
    float total = 0.0;
    for (int y=0; y<2; ++y) {
        for (int x=0; x<2; ++x) {
            float2 sampleUv = (base+float2(float(x),float(y))+0.5)/(u[3].xy);
            float4 sampleValue = definitionMap ? readStatistics(sampleUv) : readAuxiliary(sampleUv);
            float weight = (x == 0 ? 1.0-fraction.x : fraction.x)
                         * (y == 0 ? 1.0-fraction.y : fraction.y)
                         * exp(-(sampleValue.b-gray)*(sampleValue.b-gray)*22.2222222222222);
            result += sampleValue.rg*weight;
            total += weight;
        }
    }
    return result/max(total,1.0e-12);
}
const int mode = 0;
float4 editedSource(float2 p) {
    p = clamp(p,float2(0.5),(u[22].xy)-0.5);
    float2 uv = (p-(u[44].xy))/(u[43].xy);
    float4 c = readSource(uv);
    if ((bool(u[7].x))) c.rgb = srgbToLinear(c.rgb);
    if ((bool(u[46].x))) {
        float2 blurUv = (p+(u[45].x))/((u[22].xy)+2.0*(u[45].x));
        float4 blurs = readAuxiliary(blurUv);
        c.rgb = sharpenCombine(c.rgb,blurs,blurs.g);
    }
    return c;
}
float3 localContrast(float3 rgb, float pivot, float scale) {
    float3 original = rgb/scale;
    float3 c = clamp(original,0.0,1.0), root = sqrt(c);
    float y = sqrt(sum3(c)*0.3333);
    float a = y*(1.0-y)*(u[47].x);
    float p = sqrt(max(pivot/scale,0.0));
    float3 channelwise = root+(root-p)*a;
    float3 neutral = root+(dot(root,float3(0.299,0.587,0.114))-p)*a;
    return (pow(max(channelwise*0.2+neutral*0.8,0.0),float3(2.0))+original-c)*scale;
}
void run() {
    float2 p = gl_FragCoord.xy/(u[0].xy)*(u[22].xy);
    float4 c = editedSource(p);
    if (mode == 0) {
        float gray = clamp(sum3(linearToSrgb(c.rgb))*0.3333,0.0,1.0);
        writeColor(float4(gray,0.0,readStatistics(p/(u[22].xy)).rg));
    } else if (mode == 1) {
        writeColor(float4(clamp(sum3(c.rgb)*0.333333,0.0,2.0)));
    } else if (mode == 2) {
        writeColor(float4((bool(u[1].x)) ? linearToSrgb(roundToHalf(c.rgb)) : c.rgb,1.0));
    } else {
        float pivot = sampleLocalMap(p/(u[22].xy),c.rgb,true).g;
        float weight = clamp((max3(c.rgb)-1.0)/0.5,0.0,1.0);
        if (weight <= 0.0) c.rgb = localContrast(c.rgb,pivot,1.0);
        else if (weight >= 1.0) c.rgb = localContrast(c.rgb,pivot,2.0);
        else c.rgb = mix(localContrast(c.rgb,pivot,1.0),localContrast(c.rgb,pivot,2.0),weight);
        writeColor(float4((bool(u[1].x)) ? linearToSrgb(roundToHalf(c.rgb)) : c.rgb,1.0));
    }
}

};
kernel void paji_spatial_spatial_mode0_point_frag(texture2d<float> source [[texture(0)]],texture2d<float> auxiliary [[texture(1)]],texture2d<float> extra [[texture(2)]],texture2d<float> lightStatistics [[texture(3)]],texture2d<float,access::write> output [[texture(4)]],constant float4* u [[buffer(0)]],uint2 gid [[thread_position_in_grid]]) {
 if(gid.x>=output.get_width() || gid.y>=output.get_height()) return;
 S_spatial_spatial_mode0_point_frag shader={source,auxiliary,extra,lightStatistics,u,float4(float2(gid)+0.5f,0,1),float4(0)};
 shader.run();output.write(shader.outputColor,gid);
}

struct S_spatial_spatial_mode1_frag {
texture2d<float> source,auxiliary,extra,lightStatistics;
constant float4* u;float4 gl_FragCoord,outputColor;
float4 sampleNative(texture2d<float> image, float2 uv) {
    int2 size=int2(image.get_width(),image.get_height());float2 p=uv*float2(size);
    if(all(abs(fract(p)-0.5f)<float2(0.001f))) return image.read(uint2(clamp(int2(floor(p)),int2(0),size-1)));
    constexpr sampler linearSampler(coord::normalized,address::clamp_to_edge,filter::linear);
    return image.sample(linearSampler,uv);
}
float4 readSource(float2 uv) { return sampleNative(source,uv); }
float4 readAuxiliary(float2 uv) { return sampleNative(auxiliary,uv); }
float4 readExtra(float2 uv) { return sampleNative(extra,uv); }
float4 readStatistics(float2 uv) { return sampleNative(lightStatistics,uv); }
void writeColor(float4 color) { outputColor=color; }
float max3(float3 c) { return max(max(c.r, c.g), c.b); }
float sum3(float3 c) { return c.r + c.g + c.b; }
float smooth01(float t) { t = clamp(t, 0.0, 1.0); return t*t*(3.0-2.0*t); }
float3 linearToSrgb(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(1.055*pow(a, float3(0.4166667))-0.055,
                        12.92*a, 1.0-step(float3(0.0031308),a));
}
float3 srgbToLinear(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(pow((a+0.055)/1.055, float3(2.4)),
                        a/12.92, 1.0-step(float3(0.04045),a));
}
float3 roundToHalf(float3 c) { return float3(half3(c)); }
float3 sharpenCombine(float3 rgb, float4 blurs, float edge) {
    float y = blurs.r;
    float3 result = y*y + float3x3(float3(0.701428, -0.299276, -0.297756),float3(
                            -0.588161, 0.413317, -0.5857185),float3(
                            -0.113745, -0.113905, 0.884027))*rgb;
    return mix(rgb, result, edge);
}
float2 sampleLocalMap(float2 uv, float3 linearRgb, bool definitionMap) {
    if (!(bool(u[2].x))) {
        if (definitionMap) return readStatistics(uv).rr;
        return (definitionMap ? readStatistics(uv) : readAuxiliary(uv)).rg;
    }
    float gray = clamp(sum3(linearToSrgb(linearRgb))*0.3333,0.0,1.0);
    float2 p = uv*(u[3].xy)-0.5, base = floor(p), fraction = p-base;
    float2 result = float2(0.0);
    float total = 0.0;
    for (int y=0; y<2; ++y) {
        for (int x=0; x<2; ++x) {
            float2 sampleUv = (base+float2(float(x),float(y))+0.5)/(u[3].xy);
            float4 sampleValue = definitionMap ? readStatistics(sampleUv) : readAuxiliary(sampleUv);
            float weight = (x == 0 ? 1.0-fraction.x : fraction.x)
                         * (y == 0 ? 1.0-fraction.y : fraction.y)
                         * exp(-(sampleValue.b-gray)*(sampleValue.b-gray)*22.2222222222222);
            result += sampleValue.rg*weight;
            total += weight;
        }
    }
    return result/max(total,1.0e-12);
}
const int mode = 1;
float4 editedSource(float2 p) {
    p = clamp(p,float2(0.5),(u[22].xy)-0.5);
    float2 uv = (p-(u[44].xy))/(u[43].xy);
    float4 c = readSource(uv);
    if ((bool(u[7].x))) c.rgb = srgbToLinear(c.rgb);
    if ((bool(u[46].x))) {
        float2 blurUv = (p+(u[45].x))/((u[22].xy)+2.0*(u[45].x));
        float4 blurs = readAuxiliary(blurUv);
        c.rgb = sharpenCombine(c.rgb,blurs,blurs.g);
    }
    return c;
}
float3 localContrast(float3 rgb, float pivot, float scale) {
    float3 original = rgb/scale;
    float3 c = clamp(original,0.0,1.0), root = sqrt(c);
    float y = sqrt(sum3(c)*0.3333);
    float a = y*(1.0-y)*(u[47].x);
    float p = sqrt(max(pivot/scale,0.0));
    float3 channelwise = root+(root-p)*a;
    float3 neutral = root+(dot(root,float3(0.299,0.587,0.114))-p)*a;
    return (pow(max(channelwise*0.2+neutral*0.8,0.0),float3(2.0))+original-c)*scale;
}
void run() {
    float2 p = gl_FragCoord.xy/(u[0].xy)*(u[22].xy);
    float4 c = editedSource(p);
    if (mode == 0) {
        float gray = clamp(sum3(linearToSrgb(c.rgb))*0.3333,0.0,1.0);
        writeColor(float4(gray,0.0,readStatistics(p/(u[22].xy)).rg));
    } else if (mode == 1) {
        writeColor(float4(clamp(sum3(c.rgb)*0.333333,0.0,2.0)));
    } else if (mode == 2) {
        writeColor(float4((bool(u[1].x)) ? linearToSrgb(roundToHalf(c.rgb)) : c.rgb,1.0));
    } else {
        float pivot = sampleLocalMap(p/(u[22].xy),c.rgb,true).g;
        float weight = clamp((max3(c.rgb)-1.0)/0.5,0.0,1.0);
        if (weight <= 0.0) c.rgb = localContrast(c.rgb,pivot,1.0);
        else if (weight >= 1.0) c.rgb = localContrast(c.rgb,pivot,2.0);
        else c.rgb = mix(localContrast(c.rgb,pivot,1.0),localContrast(c.rgb,pivot,2.0),weight);
        writeColor(float4((bool(u[1].x)) ? linearToSrgb(roundToHalf(c.rgb)) : c.rgb,1.0));
    }
}

};
kernel void paji_spatial_spatial_mode1_frag(texture2d<float> source [[texture(0)]],texture2d<float> auxiliary [[texture(1)]],texture2d<float> extra [[texture(2)]],texture2d<float> lightStatistics [[texture(3)]],texture2d<float,access::write> output [[texture(4)]],constant float4* u [[buffer(0)]],uint2 gid [[thread_position_in_grid]]) {
 if(gid.x>=output.get_width() || gid.y>=output.get_height()) return;
 S_spatial_spatial_mode1_frag shader={source,auxiliary,extra,lightStatistics,u,float4(float2(gid)+0.5f,0,1),float4(0)};
 shader.run();output.write(shader.outputColor,gid);
}

struct S_spatial_spatial_mode2_frag {
texture2d<float> source,auxiliary,extra,lightStatistics;
constant float4* u;float4 gl_FragCoord,outputColor;
float4 sampleNative(texture2d<float> image, float2 uv) {
    int2 size=int2(image.get_width(),image.get_height());float2 p=uv*float2(size);
    if(all(abs(fract(p)-0.5f)<float2(0.001f))) return image.read(uint2(clamp(int2(floor(p)),int2(0),size-1)));
    constexpr sampler linearSampler(coord::normalized,address::clamp_to_edge,filter::linear);
    return image.sample(linearSampler,uv);
}
float4 readSource(float2 uv) { return sampleNative(source,uv); }
float4 readAuxiliary(float2 uv) { return sampleNative(auxiliary,uv); }
float4 readExtra(float2 uv) { return sampleNative(extra,uv); }
float4 readStatistics(float2 uv) { return sampleNative(lightStatistics,uv); }
void writeColor(float4 color) { outputColor=color; }
float max3(float3 c) { return max(max(c.r, c.g), c.b); }
float sum3(float3 c) { return c.r + c.g + c.b; }
float smooth01(float t) { t = clamp(t, 0.0, 1.0); return t*t*(3.0-2.0*t); }
float3 linearToSrgb(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(1.055*pow(a, float3(0.4166667))-0.055,
                        12.92*a, 1.0-step(float3(0.0031308),a));
}
float3 srgbToLinear(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(pow((a+0.055)/1.055, float3(2.4)),
                        a/12.92, 1.0-step(float3(0.04045),a));
}
float3 roundToHalf(float3 c) { return float3(half3(c)); }
float3 sharpenCombine(float3 rgb, float4 blurs, float edge) {
    float y = blurs.r;
    float3 result = y*y + float3x3(float3(0.701428, -0.299276, -0.297756),float3(
                            -0.588161, 0.413317, -0.5857185),float3(
                            -0.113745, -0.113905, 0.884027))*rgb;
    return mix(rgb, result, edge);
}
float2 sampleLocalMap(float2 uv, float3 linearRgb, bool definitionMap) {
    if (!(bool(u[2].x))) {
        if (definitionMap) return readStatistics(uv).rr;
        return (definitionMap ? readStatistics(uv) : readAuxiliary(uv)).rg;
    }
    float gray = clamp(sum3(linearToSrgb(linearRgb))*0.3333,0.0,1.0);
    float2 p = uv*(u[3].xy)-0.5, base = floor(p), fraction = p-base;
    float2 result = float2(0.0);
    float total = 0.0;
    for (int y=0; y<2; ++y) {
        for (int x=0; x<2; ++x) {
            float2 sampleUv = (base+float2(float(x),float(y))+0.5)/(u[3].xy);
            float4 sampleValue = definitionMap ? readStatistics(sampleUv) : readAuxiliary(sampleUv);
            float weight = (x == 0 ? 1.0-fraction.x : fraction.x)
                         * (y == 0 ? 1.0-fraction.y : fraction.y)
                         * exp(-(sampleValue.b-gray)*(sampleValue.b-gray)*22.2222222222222);
            result += sampleValue.rg*weight;
            total += weight;
        }
    }
    return result/max(total,1.0e-12);
}
const int mode = 2;
float4 editedSource(float2 p) {
    p = clamp(p,float2(0.5),(u[22].xy)-0.5);
    float2 uv = (p-(u[44].xy))/(u[43].xy);
    float4 c = readSource(uv);
    if ((bool(u[7].x))) c.rgb = srgbToLinear(c.rgb);
    if ((bool(u[46].x))) {
        float2 blurUv = (p+(u[45].x))/((u[22].xy)+2.0*(u[45].x));
        float4 blurs = readAuxiliary(blurUv);
        c.rgb = sharpenCombine(c.rgb,blurs,blurs.g);
    }
    return c;
}
float3 localContrast(float3 rgb, float pivot, float scale) {
    float3 original = rgb/scale;
    float3 c = clamp(original,0.0,1.0), root = sqrt(c);
    float y = sqrt(sum3(c)*0.3333);
    float a = y*(1.0-y)*(u[47].x);
    float p = sqrt(max(pivot/scale,0.0));
    float3 channelwise = root+(root-p)*a;
    float3 neutral = root+(dot(root,float3(0.299,0.587,0.114))-p)*a;
    return (pow(max(channelwise*0.2+neutral*0.8,0.0),float3(2.0))+original-c)*scale;
}
void run() {
    float2 p = gl_FragCoord.xy/(u[0].xy)*(u[22].xy);
    float4 c = editedSource(p);
    if (mode == 0) {
        float gray = clamp(sum3(linearToSrgb(c.rgb))*0.3333,0.0,1.0);
        writeColor(float4(gray,0.0,readStatistics(p/(u[22].xy)).rg));
    } else if (mode == 1) {
        writeColor(float4(clamp(sum3(c.rgb)*0.333333,0.0,2.0)));
    } else if (mode == 2) {
        writeColor(float4((bool(u[1].x)) ? linearToSrgb(roundToHalf(c.rgb)) : c.rgb,1.0));
    } else {
        float pivot = sampleLocalMap(p/(u[22].xy),c.rgb,true).g;
        float weight = clamp((max3(c.rgb)-1.0)/0.5,0.0,1.0);
        if (weight <= 0.0) c.rgb = localContrast(c.rgb,pivot,1.0);
        else if (weight >= 1.0) c.rgb = localContrast(c.rgb,pivot,2.0);
        else c.rgb = mix(localContrast(c.rgb,pivot,1.0),localContrast(c.rgb,pivot,2.0),weight);
        writeColor(float4((bool(u[1].x)) ? linearToSrgb(roundToHalf(c.rgb)) : c.rgb,1.0));
    }
}

};
kernel void paji_spatial_spatial_mode2_frag(texture2d<float> source [[texture(0)]],texture2d<float> auxiliary [[texture(1)]],texture2d<float> extra [[texture(2)]],texture2d<float> lightStatistics [[texture(3)]],texture2d<float,access::write> output [[texture(4)]],constant float4* u [[buffer(0)]],uint2 gid [[thread_position_in_grid]]) {
 if(gid.x>=output.get_width() || gid.y>=output.get_height()) return;
 S_spatial_spatial_mode2_frag shader={source,auxiliary,extra,lightStatistics,u,float4(float2(gid)+0.5f,0,1),float4(0)};
 shader.run();output.write(shader.outputColor,gid);
}

struct S_spatial_spatial_mode3_point_frag {
texture2d<float> source,auxiliary,extra,lightStatistics;
constant float4* u;float4 gl_FragCoord,outputColor;
float4 sampleNative(texture2d<float> image, float2 uv) {
    int2 size=int2(image.get_width(),image.get_height());float2 p=uv*float2(size);
    return image.read(uint2(clamp(int2(floor(p)),int2(0),size-1)));
    constexpr sampler linearSampler(coord::normalized,address::clamp_to_edge,filter::linear);
    return image.sample(linearSampler,uv);
}
float4 readSource(float2 uv) { return sampleNative(source,uv); }
float4 readAuxiliary(float2 uv) { return sampleNative(auxiliary,uv); }
float4 readExtra(float2 uv) { return sampleNative(extra,uv); }
float4 readStatistics(float2 uv) { return sampleNative(lightStatistics,uv); }
void writeColor(float4 color) { outputColor=color; }
float max3(float3 c) { return max(max(c.r, c.g), c.b); }
float sum3(float3 c) { return c.r + c.g + c.b; }
float smooth01(float t) { t = clamp(t, 0.0, 1.0); return t*t*(3.0-2.0*t); }
float3 linearToSrgb(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(1.055*pow(a, float3(0.4166667))-0.055,
                        12.92*a, 1.0-step(float3(0.0031308),a));
}
float3 srgbToLinear(float3 c) {
    float3 a = abs(c);
    return sign(c) * mix(pow((a+0.055)/1.055, float3(2.4)),
                        a/12.92, 1.0-step(float3(0.04045),a));
}
float3 roundToHalf(float3 c) { return float3(half3(c)); }
float3 sharpenCombine(float3 rgb, float4 blurs, float edge) {
    float y = blurs.r;
    float3 result = y*y + float3x3(float3(0.701428, -0.299276, -0.297756),float3(
                            -0.588161, 0.413317, -0.5857185),float3(
                            -0.113745, -0.113905, 0.884027))*rgb;
    return mix(rgb, result, edge);
}
float2 sampleLocalMap(float2 uv, float3 linearRgb, bool definitionMap) {
    if (!(bool(u[2].x))) {
        if (definitionMap) return readStatistics(uv).rr;
        return (definitionMap ? readStatistics(uv) : readAuxiliary(uv)).rg;
    }
    float gray = clamp(sum3(linearToSrgb(linearRgb))*0.3333,0.0,1.0);
    float2 p = uv*(u[3].xy)-0.5, base = floor(p), fraction = p-base;
    float2 result = float2(0.0);
    float total = 0.0;
    for (int y=0; y<2; ++y) {
        for (int x=0; x<2; ++x) {
            float2 sampleUv = (base+float2(float(x),float(y))+0.5)/(u[3].xy);
            float4 sampleValue = definitionMap ? readStatistics(sampleUv) : readAuxiliary(sampleUv);
            float weight = (x == 0 ? 1.0-fraction.x : fraction.x)
                         * (y == 0 ? 1.0-fraction.y : fraction.y)
                         * exp(-(sampleValue.b-gray)*(sampleValue.b-gray)*22.2222222222222);
            result += sampleValue.rg*weight;
            total += weight;
        }
    }
    return result/max(total,1.0e-12);
}
const int mode = 3;
float4 editedSource(float2 p) {
    p = clamp(p,float2(0.5),(u[22].xy)-0.5);
    float2 uv = (p-(u[44].xy))/(u[43].xy);
    float4 c = readSource(uv);
    if ((bool(u[7].x))) c.rgb = srgbToLinear(c.rgb);
    if ((bool(u[46].x))) {
        float2 blurUv = (p+(u[45].x))/((u[22].xy)+2.0*(u[45].x));
        float4 blurs = readAuxiliary(blurUv);
        c.rgb = sharpenCombine(c.rgb,blurs,blurs.g);
    }
    return c;
}
float3 localContrast(float3 rgb, float pivot, float scale) {
    float3 original = rgb/scale;
    float3 c = clamp(original,0.0,1.0), root = sqrt(c);
    float y = sqrt(sum3(c)*0.3333);
    float a = y*(1.0-y)*(u[47].x);
    float p = sqrt(max(pivot/scale,0.0));
    float3 channelwise = root+(root-p)*a;
    float3 neutral = root+(dot(root,float3(0.299,0.587,0.114))-p)*a;
    return (pow(max(channelwise*0.2+neutral*0.8,0.0),float3(2.0))+original-c)*scale;
}
void run() {
    float2 p = gl_FragCoord.xy/(u[0].xy)*(u[22].xy);
    float4 c = editedSource(p);
    if (mode == 0) {
        float gray = clamp(sum3(linearToSrgb(c.rgb))*0.3333,0.0,1.0);
        writeColor(float4(gray,0.0,readStatistics(p/(u[22].xy)).rg));
    } else if (mode == 1) {
        writeColor(float4(clamp(sum3(c.rgb)*0.333333,0.0,2.0)));
    } else if (mode == 2) {
        writeColor(float4((bool(u[1].x)) ? linearToSrgb(roundToHalf(c.rgb)) : c.rgb,1.0));
    } else {
        float pivot = sampleLocalMap(p/(u[22].xy),c.rgb,true).g;
        float weight = clamp((max3(c.rgb)-1.0)/0.5,0.0,1.0);
        if (weight <= 0.0) c.rgb = localContrast(c.rgb,pivot,1.0);
        else if (weight >= 1.0) c.rgb = localContrast(c.rgb,pivot,2.0);
        else c.rgb = mix(localContrast(c.rgb,pivot,1.0),localContrast(c.rgb,pivot,2.0),weight);
        writeColor(float4((bool(u[1].x)) ? linearToSrgb(roundToHalf(c.rgb)) : c.rgb,1.0));
    }
}

};
kernel void paji_spatial_spatial_mode3_point_frag(texture2d<float> source [[texture(0)]],texture2d<float> auxiliary [[texture(1)]],texture2d<float> extra [[texture(2)]],texture2d<float> lightStatistics [[texture(3)]],texture2d<float,access::write> output [[texture(4)]],constant float4* u [[buffer(0)]],uint2 gid [[thread_position_in_grid]]) {
 if(gid.x>=output.get_width() || gid.y>=output.get_height()) return;
 S_spatial_spatial_mode3_point_frag shader={source,auxiliary,extra,lightStatistics,u,float4(float2(gid)+0.5f,0,1),float4(0)};
 shader.run();output.write(shader.outputColor,gid);
}

kernel void paji_copy(texture2d<float> source [[texture(0)]],texture2d<float,access::write> output [[texture(4)]],constant float4* u [[buffer(0)]],uint2 gid [[thread_position_in_grid]]) {
 if(gid.x>=output.get_width()||gid.y>=output.get_height()) return;
 int2 p=int2(gid)+int2(u[0].xy);
 if(u[0].z>0 && (any(p<int2(0)) || p.x>=int(source.get_width()) || p.y>=int(source.get_height()))) {
     output.write(float4(0),gid); return;
 }
 p=clamp(p,int2(0),int2(source.get_width(),source.get_height())-1);
 output.write(source.read(uint2(p)),gid);
}

"""#
}

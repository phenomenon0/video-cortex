#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-ice-lib-02-windward-rime-accretion
// Wind-built rime flags on a forked mountain shrub.
precision highp float;
uniform vec2 uResolution;
out vec4 fragColor;

float hash(vec2 p) {
    vec3 q = fract(p.xyx * vec3(.1031,.11369,.13787));
    q += dot(q,q.yzx+19.19);
    return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    f = f*f*(3.0-2.0*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.0),f.x),f.y);
}
precision highp int;
uniform float uTime,uOpen;
uniform int uLightMode,uCamMode;
float px;
float n(vec2 p){return noise2(p)-.5;}
float sq(float a){return a*a;}
float fractal(vec2 p){
    float f=0.;
    float a=.54;
    for(int i=0;i<5;i++){
        f+=a*n(p);p=mat2(1.9,1.,-1.,1.9)*p+7.5;a*=.51;
    }
    return f;
}
vec3 forest(vec2 p){
    float gap=fractal(p*2.25)+.29*p.y-.11*p.x;
    gap+=.12*n(p*9.);
    vec3 col=mix(vec3(.016,.046,.067),vec3(.19,.285,.351),smoothstep(-.27,.49,gap));
    for(int j=0;j<14;j++){
        float k=float(j);
        float x=3.6*(hash(vec2(k,4))-.5)+(.48*hash(vec2(k,2))-.16)*p.y;
        float w=.035+.12*hash(vec2(k,9));
        col=mix(col,vec3(.016,.028,.043),.54*(1.-smoothstep(0.,2.*w,abs(p.x-x))));
    }
    // Broken shafts of sunlight in the out-of-focus canopy.
    for(int i=0;i<28;i++){
        float k=float(i);
        vec2 b=vec2(hash(vec2(k,12)),hash(vec2(k,3)));
        vec2 d=p-vec2(-.95,.65)-(b-.5)*1.46;
        float size=.028+.091*hash(vec2(k,2));
        col+=vec3(.16,.112,.061)*(1.-smoothstep(.37,1.29,length(d)/size))*
              (.17+.83*hash(vec2(k,16)));
    }
    vec2 v=p-vec2(-.94,.69);
    return col+vec3(.36,.22,.105)*exp(-4.7*dot(v,v))*(.78+.84*fractal(p*5.));
}
// x runs across the flow. Shared knots keep the laterals seated on the stem.
float spine(float x){
    return -.16+.13*x+.066*sin(4.3*x)+.021*sin(11.*x)+.016*n(vec2(28.*x,5));
}
float axis(float x,int id){
    if(id==0)return spine(x);
    float a=id==1?-.34:.32;
    float t=x-a;
    return spine(a)+(id==1?-.44:1.06)*t+.034*sin(8.*t)+.014*sin(19.*t);
}
// Depth, signed coverage, ice fraction and local wood coordinate
vec4 relief(vec2 p){
    vec4 best=vec4(-1.,-1.,0.,0.);
    float grain=fractal(p*vec2(145.,86.));
    float splinters=fractal(p*vec2(70.,13.));
    float coverage=-1.;
    float scallop=fractal(p*vec2(32.,16.));
    for(int i=0;i<3;i++){
        float a=i==0?-1.95:(i==1?-.34:.32);
        float b=i==0?1.01:(i==1?.905:.694);
        float x=clamp(p.x,a,b);
        if(abs(p.x-x)>.11)continue;
        float t=(x-a)/(b-a);
        float y=p.y-axis(x,i);
        float r=(i==0?.096:.047)*(1.-.81*t)*(1.+.19*n(vec2(17.*x,3.)));
        if(i==2)r*=.69+.31*smoothstep(0.,.10,t);
        float s=float(i)*23.;
        float wood=r-length(vec2(p.x-x,y))+.005*grain+.002*scallop;
        float z=sqrt(max(0.,wood*(2.*r-wood)))+.005*fractal(vec2(x*29.,y*195.));
        coverage=max(coverage,wood);
        if(wood>-px&&z>best.x)best=vec4(z,wood,0.,y);
        if(y< -.056||y>.92)continue;
        float pitch=i==0?.075:.04;
        float u=p.x+.027*scallop+.009*grain+.008*splinters;
        for(int j=-3;j<=3;j++){
            float k=floor(u/pitch)+float(j);
            float h=hash(vec2(k,s+2.));
            float root=(k+.08+.84*h)*pitch;
            if(root<a||root>b)continue;
            float v=p.y-axis(root,i);
            float growth=(i==0?.54:(i==1?.205:.22))*(.79+.65*n(vec2(root*4.,s)))*(1.-.43*smoothstep(.58,1.,root))*(.53+.64*hash(vec2(k,s+5.)));
            float f=clamp(v/growth,0.,1.);
            float dx=u-root+pitch*f*(hash(vec2(k,s+12.))-.5)*1.24;
            float width=pitch*(.69+.52*h)*(1.-.29*f*f+.23*scallop);
            float base=min(y-.005+.046*scallop+.009*grain+.006*splinters,y+.8*r-.012);
            // Secondary fingers fan from a common core.
            for(int l=-2;l<=2;l++){
                float j2=float(l);
                float seed=hash(vec2(k+17.,s+j2));
                float side=dx-width*j2*(.18+.24*f);
                float w=width*(.49+.19*seed)*(1.-(.52+.32*h)*f);
                float cap=growth*(.68+.39*seed-.077*abs(j2))-v
                      +.029*splinters+.009*grain-abs(side)*1.44;
                float edge=min(min(w-abs(side),cap*.64),base);
                // Near-facing deposits: short, offset fans overlap the long vanes.
                float run=growth*(.14+.57*hash(vec2(s+j2+71.,k)));
                float local=side+.012*scallop+.004*grain;
                float tongue=min(width*(.22+.24*seed)-abs(local),
                       run-v-1.9*abs(local)+.035*scallop+.017*grain);
                tongue=min(tongue,base+.012);
                coverage=max(coverage,tongue);
                if(tongue> -px){
                    float crest=r+pitch*(.69+.45*seed)+.83*sqrt(max(0.,tongue*width))
                       -.33*abs(dx)+.017*scallop+.007*grain+.009*splinters;
                    if(crest>best.x)best=vec4(crest,tongue,1.,y);
                }
                coverage=max(coverage,edge);
                if(edge< -px)continue;
                float height=(r*.94+pitch*(.15+.61*hash(vec2(k,s+22.))+.22*seed))
                    *(1.-.56*f*f)-.36*abs(dx)+.95*sqrt(max(0.,edge*w))
                    +.009*scallop+.0038*grain+.006*splinters;
                if(height>best.x)best=vec4(height,edge,1.,y);
            }
        }
    }
    best.y=coverage;return best;
}
vec3 shade(vec2 p,vec4 m){
    float e=max(px*.84,.00135);
    vec2 d=vec2(e,0);
    vec4 h=max(vec4(relief(p+d).x,relief(p-d).x,relief(p+d.yx).x,relief(p-d.yx).x),vec4(m.x-.013));
    vec3 normal=normalize(vec3(h.y-h.x,h.w-h.z,2.*e));
    vec3 light=normalize(uLightMode==2?vec3(-1,.12,.08):uLightMode==3?vec3(.46,.86,-.45):vec3(-.78,.63,.34));
    float occ=1.;
    for(int j=1;j<=5;j++){
        float t=.007*float(j*j);
        float dh=relief(p+light.xy*t).x-m.x;
        occ=min(occ,smoothstep(-.68,.22,light.z-dh/t));
    }
    float key=max(0.,dot(normal,light));
    float sky=.6+.36*normal.y;
    float fine=n(p*371.);
    float edge=exp(-max(m.y,0.)*105.);
    vec3 warmth=vec3(1.,.81,.61);
    vec3 lit=vec3(.128,.246,.37)*sky*(.44+.56*occ)+warmth*(key*1.29+.074)*occ;
    if(m.z<.5){
        float grain=fractal(vec2(p.x*24.,m.w*166.));
        float scar=smoothstep(.23,.42,fractal(vec2(p.x*120.,m.w*69.)+3.));
        lit+=vec3(.15,.158,.174)*(.68+.32*normal.z);
        return .23*scar+lit*mix(vec3(.044,.022,.015),vec3(.46,.183,.066),smoothstep(-.21,.48,grain))+vec3(.013,.008,.006)*(1.+grain);
    }
    float spec=pow(max(0.,dot(normal,normalize(light+vec3(0,0,1)))),48.);
    return lit*(1.+fine*.31)+vec3(.032,.061,.086)+occ*(.24*edge+spec*2.4)+edge*(uLightMode==3?.78:.025);
}
float flurry(vec2 p,float phase,float size,float cells){
    vec2 q=p*size+vec2(.12*sin(6.283185*phase+p.y*2.),phase*cells+.47*sin(p.x*4.)+.18*sin(6.283185*phase));
    vec2 id=floor(q);id.y=mod(id.y,cells);
    vec2 f=fract(q)-.5-.70*vec2(hash(id)-.5,hash(id+1.)-.5);
    float rad=.61+.67*hash(id+23.);
    return exp(-sq(f.x/(.022*rad))-sq(f.y/(.051*rad)))*smoothstep(.33,.99,hash(id+7.));
}
void main(){
    float phase=fract(uTime/3.),a=6.2831853*phase;
    float zoom=uCamMode==1?.41:1.;
    px=2.*zoom/uResolution.y;
    vec2 uv=(gl_FragCoord.xy-uResolution*.5)*px;
    vec2 q=mat2(.8,-.6,.6,.8)*(uv+vec2(.063,-.044)*zoom);
    vec3 c=forest(uv);
    c+=.13*flurry(q,phase,7.,19.)+.09*flurry(q+6.,phase,4.5,15.);
    float bend=.022*sin(a)+.009*sin(2.*a+.83)+.004*sin(3.*a);
    vec2 pivot=vec2(-1.6,-.4);
    vec2 p=pivot+mat2(cos(bend),sin(bend),-sin(bend),cos(bend))*(q-pivot);
    vec4 m=relief(p);
    if(m.y>-px)c=mix(c,shade(p,m),smoothstep(-px,px,m.y));
    c+=.13*flurry(q+2.,phase,2.7,9.);
    // Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}

#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-construction-lib-10-overlapping-slate-shingles
// Blue slate | double-lapped courses and a clipped-corner ornamental band.
// WebGL2: draw a fullscreen triangle. Set uResolution to the viewport in pixels.
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
uniform int uLightMode;
uniform int uCamMode;
uniform float uOpen;
out vec4 fragColor;
float rnd(vec2 id){
    uvec2 p=uvec2(ivec2(floor(id)));
    uint v=p.x*1597334677u ^ p.y*3812015801u ^ 1013904223u;
    v=(v^(v>>16u))*2246822519u;
    return float(v^(v>>13u))*(1./4294967296.);
}
float noiseAt(vec2 p){
    vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
    return mix(mix(rnd(i),rnd(i+vec2(1,0)),f.x),mix(rnd(i+vec2(0,1)),rnd(i+1.),f.x),f.y);
}
float fb(vec2 p){
    mat2 m=mat2(1.74,1.01,-1.01,1.74);
    return .55*noiseAt(p)+.27*noiseAt(m*p+11.)+.13*noiseAt(m*m*p-7.)+.05*noiseAt(m*m*m*p+29.);
}
mat2 rot(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
float sq(float a){return a*a;}
// Coordinates in slate widths, parallel to the cleavage planes.
// At every gauge interval the next sheet rises by exactly one thickness.
const float gauge=.59, thick=.029;
float sat(float x){return clamp(x,0.,1.);}
float field(vec2 p){return fb(p)-.5;}
float stagger(float r){return .5*mod(r,2.)+.032*sin(7.*r);}
vec2 tile(vec2 p,float r){return vec2(floor(p.x+stagger(r)),r);}
vec2 local(vec2 p,vec2 id){
    vec2 q=p-vec2(id.x+.5-stagger(id.y),id.y*gauge);
    q.y+=.025*(rnd(id+31.)-.5)+q.x*.026*(rnd(id+17.)-.5);
    return q;
}
// Signed inset from the closest dressed edge, including hand nibbled cuts.
float inset(vec2 p,vec2 id){
    vec2 q=local(p,id);
    float cut=id.y==0.||id.y==1.?.196:.016;
    float x=.493-abs(q.x);
    float d=min(1.56-q.y,min(x,min(q.y,(x+q.y-cut)*.7071)));
    if(d>.045||d<-.04)return d;
    vec2 a=q+id*5.;
    float scallop=noiseAt(a*23.)+.53*noiseAt(a*74.)+.24*noiseAt(a*184.);
    return d-(1.-smoothstep(.031,.045,abs(d)))*(.009*(scallop-.72)+.013*smoothstep(.71,.97,noiseAt(a*11.)));
}
// Evaluate both jambs when the light footprint crosses a butt joint.
float cover(vec2 p,float r){
    vec2 id=tile(p,r);
    float d=inset(p,id);
    float x=local(p,id).x;
    if(abs(x)>.44)d=max(d,inset(p,id+vec2(sign(x),0.)));
    return d;
}
// Steps where the split jumps between adjacent foliation planes
float relief(vec2 p,float edge,float seed){
    vec2 f=rot(.9*seed-.37)*p;
    float bed=field(f*vec2(3.,6.));
    float leaf=field(f*vec2(7.,22.)+bed*.83);
    float split=bed+.42*leaf;
    float h=.005*bed+.002*leaf+.00095*smoothstep(-.034,.021,split)
          +.0012*smoothstep(.125,.16,split)+.0008*smoothstep(-.183,-.15,split);
    h+=.00055*field(f*vec2(37.,117.))+.00023*noiseAt(p*243.);
    float flake=edge-.026*field(p*22.);
    return h-.004*(1.-smoothstep(-.004,.016,flake))-.002*(1.-smoothstep(.001,.004,edge));
}
vec3 shade(vec2 p,vec2 id,float depth,vec3 V,vec3 L,float px){
    vec2 q=local(p,id);
    float seed=rnd(id);
    vec2 a=q+vec2(rnd(id+71.),rnd(id-18.))*61.;
    vec2 dx=vec2(max(.0013,px*.55),0.);
    vec2 slope=vec2(
      relief(a-dx,inset(p-dx,id),seed)-relief(a+dx,inset(p+dx,id),seed),
      relief(a-dx.yx,inset(p-dx.yx,id),seed)-relief(a+dx.yx,inset(p+dx.yx,id),seed))/(2.*dx.x);
    vec3 N=normalize(vec3(slope,1.));
    float grain=field(rot(.52)*a*169.);
    float bloom=field(a*4.+.4*field(a*19.));
    float seam=field(rot(seed)*a*vec2(7.,30.)+bloom*1.5);
    float rust=smoothstep(.20,.37,bloom+.28*grain+.29*seam)*(.15+.85*rnd(id+13.));
    vec3 stone=mix(vec3(.032,.047,.069),vec3(.104,.124,.137),seed);
    stone=mix(stone,vec3(.135,.089,.047),rust*.79);
    stone*=1.+.88*bloom+.64*grain+.29*seam+.23*field(a*vec2(52.,8.));
    float ao=1.,visibility=1.;
    for(int k=1;k<=2;k++){
        float r=id.y+float(k);
        float rise=thick*(float(k)+depth);
        vec2 s=p+L.xy*rise/L.z;
        float d=cover(s,r);
        vec2 mid=mix(p,s,.55);
        d=max(d,cover(mid,r));
        if(k==2) d=max(d,cover(mix(p,s,.20),r));
        float pen=.005+.16*rise/L.z;
        visibility*=1.-smoothstep(-pen,pen,d);
        float gap=max(0.,-cover(p,r));
        ao*=.32+.68*smoothstep(0.,.114,gap);
    }
    float rough=.19+.16*bloom+.11*rust+.075*rnd(id+5.);
    if(depth>0.){
        vec2 b=vec2(.007,0.);
        vec2 side=vec2(inset(p-b,id)-inset(p+b,id),inset(p-b.yx,id)-inset(p+b.yx,id));
        float band=depth*7.+grain*.36+field(a*33.);
        float layer=noiseAt(vec2((a.x+a.y)*18.,band))+.34*noiseAt(vec2((a.x+a.y)*54.,band*2.5));
        N=normalize(vec3(side*74.,.07+.44*(layer-.5)));
        // Fresh exposed laminae carry little of the oxidised face colour.
        stone=mix(vec3(.043,.057,.071),vec3(.095,.107,.117),seed)
              *(.51+1.15*layer+.28*field(a*115.+depth*7.));
        rough=.49;
        ao*=1.-.52*depth;
    }
    vec3 H=normalize(L+V);
    float spec=exp(-max(0.,1.-dot(H,N))*2./sq(rough))*.0078/sq(rough);
    vec3 sky=vec3(.55,.76,1.)*(.51+.42*N.z+.17*N.y);
    vec3 sun=vec3(1.,.836,.65)*2.65*max(0.,dot(L,N))*visibility;
    if(depth>0.)sky+=vec3(.18,.19,.21);
    return (sky*stone+sun*(stone+spec))*ao+vec3(.002,.003,.005);
}
vec3 render(vec2 uv,float px){
    vec2 t=rot(-.21)*uv*(uCamMode==1?1.22:3.05);
    vec2 p=t*vec2(1.,1.48)/(1.-.146*t.y)+vec2(.165,.32);
    vec3 V=normalize(vec3(.29,-5.4,5.)-vec3(p,0.));
    float phase=6.283185307*fract(uTime/3.);
    vec3 source=vec3(3.65*cos(phase),4.5+1.2*sin(phase),3.4+.88*sin(phase));
    if(uLightMode==2)source=vec3(-6.,3.+2.*cos(phase),1.35+.36*sin(phase));
    if(uLightMode==3)source=vec3(2.7*cos(phase),7.,1.72+.45*sin(phase));
    vec3 L=normalize(source-vec3(p,0.));
    float base=floor(p.y/gauge);
    for(int j=1;j>=-2;j--){
        float r=base+float(j);
        vec2 at=p+V.xy/V.z*(thick*(r-p.y/gauge));
        vec2 id=tile(at,r);
        float d=inset(at,id);
        if(d>=0.)return shade(at,id,0.,V,L,px);
        if(d<-.104)continue;
        for(int i=1;i<=12;i++){
            float z=float(i)/12.;
            vec2 w=at-V.xy/V.z*(thick*z);
            vec2 other=tile(w,r);
            float e=inset(w,other);
            if(e>=0.){
                float lo=z-1./12.;
                for(int h=0;h<4;h++){
                    float m=.5*(lo+z);
                    vec2 test=at-V.xy/V.z*(thick*m);
                    if(inset(test,other)>=0.)z=m; else lo=m;
                }
                w=at-V.xy/V.z*(thick*z);
                return shade(w,other,z,V,L,px);
            }
        }
    }
    return vec3(.002);
}
// Narkowicz ACES fit
void main(){
    vec2 res=max(uResolution,vec2(1.));
    vec2 uv=(gl_FragCoord.xy-.5*res)/res.y;
    float px=(uCamMode==1?1.22:3.05)/res.y;
    vec2 offset=vec2(.23,.27)/res.y;
    vec3 c=.5*(render(uv+offset,px)+render(uv-offset,px));
    c*=.74*max(.62,1.-.24*dot(uv,uv));
    c=pow(clamp((c*(2.51*c+.03))/(c*(2.43*c+.59)+.14),0.,1.),vec3(.45455));
    if(uLightMode==1)c=vec3(dot(c,vec3(.213,.715,.072)));
    fragColor=vec4(c,1.);
}

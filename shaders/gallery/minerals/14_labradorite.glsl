#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-minerals-lib-14-labradorite
// Labradorite
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
out vec4 fragColor;

float hash2(vec2 cell) {
    uvec2 v = uvec2(ivec2(floor(cell)));
    uint n = (v.x * 1597334677u) ^ (v.y * 3812015801u);
    n = (n ^ (n >> 16u)) * 2246822519u;
    return float(n ^ (n >> 13u)) / 4294967296.;
}

float noise2(vec2 p) {
    vec2 cell = floor(p), f = fract(p);
    f = f*f*(3.-2.*f);
    return mix(mix(hash2(cell),hash2(cell+vec2(1,0)),f.x),
               mix(hash2(cell+vec2(0,1)),hash2(cell+1.),f.x), f.y);
}

float cloud(vec2 p) {
    return .52*noise2(p)+.27*noise2(p*2.13+5.)+.14*noise2(p*4.37-9.)+.07*noise2(p*9.17);
}

mat2 rot(float a) { return mat2(cos(a),sin(a),-sin(a),cos(a)); }

uniform int uLightMode,uCamMode;
uniform float uOpen;
float sq(float a){return a*a;}
float sat(float a){return clamp(a,0.,1.);}
float outline(vec2 p){
    return max(max(max(abs(p.x+.20*p.y-.025)-.99,abs(p.y-.14*p.x+.02)-.64),
                   max(.81*p.x+.70*p.y-.84,-.75*p.x+.72*p.y-.83)),
               max(max(.70*p.x-.69*p.y-.88,-.77*p.x-.63*p.y-.87),.26*p.x+p.y-.68));
}
// Linear interpolation on triangular facets leaves sharp changes of slope.
float facets(vec2 p){
    vec2 i=floor(p),f=fract(p);
    return hash2(i)*(1.-max(f.x,f.y))+hash2(i+1.)*min(f.x,f.y)
        +hash2(i+(f.x>f.y?vec2(1,0):vec2(0,1)))*abs(f.x-f.y)-.5;
}
float rock(vec3 p){
    vec2 q=rot(.41)*p.xz;
    vec2 u=vec2(q.x+.53*q.y,p.y-.17*q.x+.26*q.y);
    float a=facets(u*vec2(4.,6.)),b=facets(rot(.42)*u*vec2(11.,23.));
    float c=facets(u*vec2(42.,92.));
    float side=outline(p.xz)+a*.108+.036*b+.009*c+.08*facets(p.xz*4.);
    float h=p.y-.245-.074*p.x+.026*p.z;
    float chip=side+.048+.033*b+.008*c+.11*facets(q*7.);
    return max(max(h,-.19-p.y),max(side,max(chip+.76*h,side-.58*(p.y+.045)+.063*a)));
}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1,-1);float e=.00065;
    return normalize(k.xyy*rock(p+k.xyy*e)+k.yyx*rock(p+k.yyx*e)+k.yxy*rock(p+k.yxy*e)+k.xxx*rock(p+k.xxx*e));
}
float shadow(vec3 p,vec3 l){
    float s=1.,t=.009;
    for(int i=0;i<36;i++){
        float h=rock(p+t*l);
        s=min(s,4.*h/t);
        t+=max(.008,h*.65);
        if(s<.01 || t*l.y>.58)break;
    }
    return sat(s);
}
// Approximate first-order interference with broadened sensor responses.
vec3 flash(vec2 q,vec3 halfRay,float oblique){
    vec2 s=rot(.59)*q;
    float split=s.x-.17*s.y+.027*(cloud(s*18.)-.5);
    float branch=smoothstep(.008,.012,split+.29);
    float y=s.y+.14*branch+.006*cloud(s*10.);
    float twin=facets(vec2(y*12.,s.x*.8+1.))+.5;
    float fine=noise2(vec2(y*154.,s.x*6.));
    float plume=cloud(s*vec2(4.,7.)+4.);
    float fault=facets(s*vec2(4.,8.)+.06*cloud(s*33.));
    float plate=smoothstep(-.014,.014,fault+.07);
    float island=smoothstep(.41,.64,plume+.32*fault);
    float z=abs(.58*s.x-.53*s.y+.19*branch+.21*(plume-.5));
    float spacing=154.+31.*smoothstep(.23,.64,z)+11.*(twin-.5)+9.*(plate-.5)+5.*(fine-.5)+13.*island;
    float wavelength=3.1*spacing*oblique;
    vec3 d=(wavelength-vec3(592,534,466))/vec3(35,33,38);
    vec3 tint=exp(-.5*d*d)*vec3(1.,.87,1.19)+.009;
    vec2 tilt=vec2(.23*(twin-.5)+.145*(branch-.5)+.079*(plate-.5),.19*(plume-.5)+.14*fault);
    vec2 err=(halfRay.xz-tilt-vec2(-.116,.034))/vec2(.111,.143);
    float lit=exp(-dot(err,err));
    float stria=noise2(s*vec2(18,367));
    return tint*lit*(.22+.88*plume)*(.38+.62*plate)*(.4+.60*smoothstep(.05,.32,abs(fault+.07)))*(.52+.74*fine)*(.68+.6*stria);
}
vec3 shade(vec2 uv){
    float a=6.2831853*fract(uTime/3.)-2.513274;
    vec3 lamp=vec3(-.40+1.41*sin(a),2.24,-1.52+.45*cos(a));
    if(uLightMode==2)lamp=vec3(-3.,.93+.25*cos(a),sin(a));
    if(uLightMode==3)lamp=vec3(sin(a),1.39,-3.);
    vec3 eye=normalize(vec3(.23,1.43,1.18)),r=normalize(cross(vec3(0,1,0),eye)),up=cross(eye,r);
    vec3 aim=vec3(0,.087,0);
    if(uCamMode==1){uv*=.40;aim+=vec3(.05,.12,0);}
    vec3 o=aim+eye*4.8,d=normalize(-eye*4.8+r*uv.x+up*uv.y);
    float floorT=(-.19-o.y)/d.y,t=(.37-o.y)/d.y;
    bool hit=false;
    for(int i=0;i<112;i++){
        float h=rock(o+t*d);
        if(h<.00025){hit=true;break;}
        t+=h*(h>.19?.62:.34);
        if(t>=floorT)break;
    }
    vec3 p=o+d*(hit?t:floorT),l=normalize(lamp-p);
    if(!hit){
        float penumbra=outline(p.xz)+.083;
        for(int k=1;k<=6;k++){
            float height=.065*float(k);
            penumbra=min(penumbra,outline(p.xz+height*l.xz/l.y)+max(0.,.09-height*.56));
        }
        float v=smoothstep(-.16,.22,penumbra),contact=smoothstep(-.1,.29,outline(p.xz));
        float grain=.43+cloud(p.xz*6.)*.28+.27*noise2(p.xz*324.);
        return vec3(.049,.055,.062)*grain*(.19+.81*v)*(.49+.51*contact)*exp(-.24*dot(p.xz,p.xz));
    }
    vec3 n=normalAt(p),h=normalize(l-d);
    vec2 q=rot(.59)*p.xz;
    float grain=noise2(q*287.+p.y*119.);
    float grit=cloud(q*13.+p.y*14.);
    float f=p.y-.245-.074*p.x+.026*p.z;
    if(f<-.00029){
        vec2 st=vec2(q.x-.61*q.y,p.y+.13*q.y);
        // Blend projections to keep the grain scale on sloping chips.
        vec3 w=n*n;
        grain=dot(w,vec3(noise2(p.zy*295.),noise2(p.xz*295.),noise2(p.xy*295.)));
        grit=.53*dot(w,vec3(cloud(p.zy*20.),cloud(p.xz*20.),cloud(p.xy*20.)))
             +.25*noise2(st*vec2(55,124))+.22*grain;
        float cleave=noise2(st*vec2(28.,127.));
        float v=shadow(p+n*.004,l);
        float key=max(0.,dot(l,n))*v;
        float sparkle=pow(max(dot(h,n),0.),36.)*v;
        vec3 base=mix(vec3(.017,.018,.023),vec3(.139,.143,.139),smoothstep(.28,.78,grit*.69+cleave*.31));
        float glint=pow(max(0.,dot(normalize(vec3(.63,.67,.39))-d,n)*.54),14.);
        float occlusion=sat(rock(p+n*.042)/.042);
        return .0026+.037*min(glint,1.)*grain+(.53+.47*occlusion)*base*(.39+.94*key+.19*n.y)*(.36+.89*grain+.49*cleave)+sparkle*.33;
    }
    vec3 view=refract(d,n,1./1.55),illum=-refract(-l,n,1./1.55);
    vec3 halfRay=normalize(illum-view);
    vec3 fire=vec3(0);
    for(int i=0;i<4;i++){
        float z=float(i);
        fire+=flash(p.xz+view.xz*(.005+.018*z),halfRay,dot(illum,halfRay))*(.46-.10*z);
    }
    float crack=q.x-.17*q.y+.027*(cloud(q*18.)-.5)+.28;
    float vein=q.y-.18*q.x-.16+.024*cloud(q*21.);
    float mask=smoothstep(.0004,.005,abs(crack))*smoothstep(.0001,.003,abs(vein));
    float clouding=cloud(q*vec2(6.,13.));
    float dust=smoothstep(.81,.99,noise2(q*vec2(128,278))+.43*(clouding-.5));
    float oxide=smoothstep(.56,.84,.57*clouding+.43*noise2(q*vec2(39,74))+.11*(grain-.5));
    // Secondary breaks terminate at the principal cleavage.
    float fractures=0.,flecks=0.;
    for(int j=0;j<9;j++){
        float k=float(j),seed=hash2(vec2(73,k));
        vec2 t=rot((seed-.5)*.46)*q;
        float m=t.y+hash2(vec2(k,93)) *1.4-.7+.023*(cloud(q*21.+k)-.5)+.003*(grain-.5);
        float strength=smoothstep(.0,.23,crack)*smoothstep(.23,.72,cloud(q*6.+k));
        fractures+=strength*exp(-abs(m)*609.);
        flecks+=strength*exp(-abs(m-.0025)*890.)*grain;
    }
    vec3 body=vec3(.016,.021,.026)*(.28+grit*1.35+oxide*1.2);
    vec3 col=(body+fire)*(.16+.84*mask)*(1.-.94*dust)*(1.-.9*oxide)*exp(-2.6*fractures);
    col+=vec3(.39,.36,.31)*(exp(-abs(crack-.004)*620.)*grit+flecks);
    vec3 refl=reflect(d,n);
    vec2 e=(refl-l).xz;
    float softbox=exp(-sq(e.x/.10)-sq(e.y/.37));
    return col+.002+.042*softbox+.057*exp(-sq((refl.x+.355)/.022));
}
vec3 film(vec3 c){
    // ACES approximation by Krzysztof Narkowicz
    return pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
}
void main(){
    float px=1.99/min(uResolution.y,uResolution.x*.77);
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)*px,j=px*vec2(.24,.19);
    vec3 c=.5*(film(shade(uv+j))+film(shade(uv-j)));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}

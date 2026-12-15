#version 300 es
// Bath sponge | credit.md#shader-fungi_marine-lib-08-bath-sponge-oscula-canals
// Hoskins hashes, Quilez distance blends and tetrahedral normals, Narkowicz filmic curve. See THIRD_PARTY_NOTICES.md.
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;

// -----------------------------------------------------------------------------
// Hash & 3D Value / Worley Noise Helpers
// -----------------------------------------------------------------------------
float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}

vec3 hash33(vec3 p3) {
    p3 = fract(p3 * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yxx) * p3.zyx);
}

float vnoise(vec3 x) {
    vec3 i = floor(x);
    vec3 f = fract(x);
    f = f * f * (3.0 - 2.0 * f);

    float n000 = hash13(i + vec3(0.0, 0.0, 0.0));
    float n100 = hash13(i + vec3(1.0, 0.0, 0.0));
    float n010 = hash13(i + vec3(0.0, 1.0, 0.0));
    float n110 = hash13(i + vec3(1.0, 1.0, 0.0));
    float n001 = hash13(i + vec3(0.0, 0.0, 1.0));
    float n101 = hash13(i + vec3(1.0, 0.0, 1.0));
    float n011 = hash13(i + vec3(0.0, 1.0, 1.0));
    float n111 = hash13(i + vec3(1.0, 1.0, 1.0));

    float nx00 = mix(n000, n100, f.x);
    float nx10 = mix(n010, n110, f.x);
    float nx01 = mix(n001, n101, f.x);
    float nx11 = mix(n011, n111, f.x);

    float nxy0 = mix(nx00, nx10, f.y);
    float nxy1 = mix(nx01, nx11, f.y);

    return mix(nxy0, nxy1, f.z);
}

float fbm3(vec3 p) {
    float v = 0.0;
    float a = 0.5;
    mat3 rot = mat3(
         0.00,  0.80,  0.60,
        -0.80,  0.36, -0.48,
        -0.60, -0.48,  0.64
    );
    for (int i = 0; i < 4; i++) {
        v += a * vnoise(p);
        p = rot * p * 2.03 + vec3(17.1, 31.7, 11.3);
        a *= 0.5;
    }
    return v;
}

// 3D Worley distance (returns vec2(F1, F2 - F1)) for ostia pores & septa
vec2 worley3D(vec3 p) {
    vec3 n = floor(p);
    vec3 f = fract(p);
    float d1 = 8.0;
    float d2 = 8.0;
    for (int k = -1; k <= 1; k++) {
        for (int j = -1; j <= 1; j++) {
            for (int i = -1; i <= 1; i++) {
                vec3 g = vec3(float(i), float(j), float(k));
                vec3 o = hash33(n + g);
                vec3 r = g + o * 0.82 + 0.09 - f;
                float d = dot(r, r);
                if (d < d1) {
                    d2 = d1;
                    d1 = d;
                } else if (d < d2) {
                    d2 = d;
                }
            }
        }
    }
    float f1 = sqrt(d1);
    float f2 = sqrt(d2);
    return vec2(f1, f2 - f1);
}


// -----------------------------------------------------------------------------
// SDF Primitives & Smooth Booleans
// -----------------------------------------------------------------------------
float smin(float a, float b, float k) {
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * k * 0.25;
}

float smax(float a, float b, float k) {
    return -smin(-a, -b, k);
}


float sdTaperedCapsule(vec3 p, vec3 a, vec3 b, float ra, float rb) {
    vec3 pa = p - a;
    vec3 ba = b - a;
    float h = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
    return length(pa - ba * h) - mix(ra, rb, h);
}

// -----------------------------------------------------------------------------
// Six growth axes. Each outlet continues through its own shoulder into
// a branching collector. Radius measured perpendicular to the local axis.
void outlet(vec3 p,vec3 root,vec3 tip,float r,float size,inout float skin,inout float lumen){
    vec3 axis=normalize(tip-root);
    skin=smin(skin,sdTaperedCapsule(p,mix(root,tip,.37),tip,size,r*1.56+.024),.145);
    lumen=smin(lumen,sdTaperedCapsule(p,root,tip+axis*.34,r*.51,r*1.23),.039);
    vec3 across=normalize(cross(axis,vec3(0,0,1)));
    vec3 a=mix(root,tip,.42);
    lumen=smin(lumen,sdTaperedCapsule(p,a,a+across*size*.66-axis*.09,.047,.017),.033);
    lumen=smin(lumen,sdTaperedCapsule(p,a,a-across*size*.54-axis*.105,.043,.021),.036);
}
float cut;
vec4 tissue(vec3 p){
    vec3 q=p+.065*sin(4.2*p.yzx+sin(3.7*p.zxy))+.018*sin(12.*p.zxy+1.4*sin(7.*p.yzx));
    float skin=length((q-vec3(0,.32,0))*vec3(.61,1.,.78))-.556;
    skin=smin(skin,length(q-vec3(-.64,.37,.06))-.478,.21);
    skin=smin(skin,length(q-vec3(.63,.29,-.09))-.45,.17);
    skin=smin(skin,length(q-vec3(.33,.29,.42))-.39,.14);
    float lumen=sdTaperedCapsule(q,vec3(-.54,.3,0),vec3(.58,.29,0),.105,.077);
    outlet(q,vec3(-.27,.32,0),vec3(-.37,1.024,.103),.129,.435,skin,lumen);
    outlet(q,vec3(.33,.3,0),vec3(.565,.858,.155),.103,.36,skin,lumen);
    outlet(q,vec3(.08,.31,0),vec3(.15,.76,.54),.078,.308,skin,lumen);
    outlet(q,vec3(-.52,.31,0),vec3(-.84,.79,.36),.069,.29,skin,lumen);
    lumen=smin(lumen,sdTaperedCapsule(q,vec3(.05,.32,0),vec3(.07,.39,-.32),.068,.054),.035);
    outlet(q,vec3(.07,.39,-.32),vec3(.104,.898,-.357),.078,.32,skin,lumen);
    outlet(q,vec3(.48,.3,0),vec3(.94,.56,.27),.046,.234,skin,lumen);
    float relief=.049*(vnoise(p*6.)-.5)+.031*(vnoise(p*13.+2.)-.5);
    float exposed=smoothstep(.018,.14,lumen);
    skin+=relief*(.29+.71*exposed);
    lumen+=relief*.29;
    float d=smax(skin,-lumen,.031);
    float plane=mix(p.z,q.z-.142*q.y+.038,smoothstep(.45,1.,uOpen))-cut;
    d=max(d,plane);
    float holes=0.;
    if(d<.08){
        vec3 w=(p+.152*(q-p))*28.;
        float cells=vnoise(w);
        float lace=vnoise(p*53.+1.2*cells);
        holes=smoothstep(.44,.85,cells+.24*(lace-.5));
        d+=(1.-.71*smoothstep(-.03,.0,plane))*(.32+.68*exposed)*(.024*holes-.009+.008*(lace-.5));
    }
    return vec4(smax(d,-p.y-.009,.045),lumen,holes,plane);
}
float field(vec3 p){return tissue(p).x;}
vec3 normalAt(vec3 p){
    vec2 k=vec2(1,-1);
    float e=.0016;
    return normalize(k.xyy*field(p+k.xyy*e)+k.yyx*field(p+k.yyx*e)+k.yxy*field(p+k.yxy*e)+k.xxx*field(p+k.xxx*e));
}
float shadow(vec3 p,vec3 l){
    float t=.024,s=1.;
    for(int i=0;i<42;i++){
        float d=field(p+l*t);
        s=min(s,3.8*d/t);
        if(s<.001||t>2.9)break;
        t+=max(.013,d*.75);
    }
    return smoothstep(0.,1.,s);
}
float sat(float x){return clamp(x,0.,1.);}
vec3 shade(vec3 p,vec3 eye,bool object){
    vec3 l=normalize(vec3(-.72,1.,.36));
    if(uLightMode==2)l=normalize(vec3(-1,.24,.08));
    if(uLightMode==3)l=normalize(vec3(.26,.53,-1));
    vec3 n=object?normalAt(p):vec3(0,1,0);
    float sh=shadow(p+.012*n,l);
    float ao=0.;
    for(int i=0;i<5;i++){
        float h=.016*exp2(float(i)*1.16);
        ao+=.2*sat(min(field(p+n*h),p.y+n.y*h)/h);
    }
    if(!object){
        float pool=exp(-.33*dot(p.xz+vec2(.8,.3),p.xz+vec2(.8,.3)));
        float grain=fbm3(p*5.)+.26*vnoise(p*175.);
        return .002+vec3(.054,.081,.092)*(.66+.62*grain)*(.21+.91*pool)*(.25+.75*sh)*(.2+.8*ao);
    }
    vec4 h=tissue(p);
    float inside=1.-smoothstep(.0,.055,h.y);
    float section=smoothstep(-.022,.0,h.w);
    vec2 w=worley3D(p*83.+.65*vnoise(p*42.)+.16*sin(89.*p.yzx));
    float ridge=1.-smoothstep(.01,.22,w.y);
    float pit=1.-smoothstep(.14,.49,w.x);
    float grain=vnoise(201.*p);
    float thread=1.-smoothstep(.015,.13,abs(vnoise(p*125.+w.x)-.5));
    float weave=thread*(.4+.6*ridge);
    pit*=.48+.52*smoothstep(.26,.69,vnoise(p*24.));
    float mottle=fbm3(3.6*p)+.16*p.y;
    vec3 dye=mix(vec3(.29,.102,.023),vec3(.92,.62,.26),smoothstep(.2,.9,mottle));
    dye=mix(dye,vec3(.86,.55,.25),.63*section);
    dye*=max(.095,.78+.26*ridge-.67*pit+.36*weave+.60*(grain-.5));
    dye*=mix(vec3(1),vec3(.49,.34,.2),h.z);
    dye*=mix(vec3(1),vec3(.55,.45,.3),inside);
    float key=sat((dot(n,l)+.19)/1.19);
    float edge=pow(1.-sat(dot(n,eye)),3.);
    float rim=sat(dot(n,normalize(vec3(.63,.5,-.62))));
    vec3 fill=vec3(.18,.21,.25)*(.68+.32*n.y)+vec3(.13,.062,.02)*sat(-n.y);
    vec3 color=dye*(fill*ao*ao+vec3(1,.9,.73)*key*(.13+.93*sh)*ao+
                   vec3(.52,.52,.48)*rim*ao*(.31+edge));
    color+=vec3(.22,.132,.051)*edge*ao*ao*(.38+ridge)*(1.-inside);
    color+=dye*uOpen*sat(dot(n,eye))*.19*(.5+.5*ao);
    return color+.0028;
}
vec3 sampleView(vec2 xy){
    float a=6.28318530718*fract(uTime/3.);
    cut=mix(1.45,.0,smoothstep(0.,1.,uOpen));
    bool closeup=uCamMode==1;
    float az=.15+.26*sin(a);
    float tilt=.66+.095*cos(a)-.24*uOpen;
    vec3 eye=vec3(sin(az)*cos(tilt),sin(tilt),cos(az)*cos(tilt));
    vec3 right=normalize(cross(vec3(0,1,0),eye)),up=cross(eye,right);
    vec3 center=closeup?mix(vec3(-.28,.996,.134),vec3(-.18,.68,0),uOpen):vec3(0,.49,0);
    vec2 uv=(xy-.5*uResolution)*(closeup?.87:2.07)/uResolution.y;
    vec3 ro=center+eye*5.;
    vec3 rd=normalize(-eye*5.+right*uv.x+up*uv.y);
    float floorT=-ro.y/rd.y;
    float t=3.35,prev=t;
    bool hit=false;
    for(int i=0;i<220;i++){
        if(t>min(6.65,floorT))break;
        float d=field(ro+t*rd);
        if(d<.00054){
            if(d<0.)for(int j=0;j<5;j++){
                float mid=.5*(prev+t);
                if(field(ro+mid*rd)<0.)t=mid;else prev=mid;
            }
            hit=true;break;
        }
        prev=t;
        t+=d>.081?.73*d:.41*d;
    }
    vec3 c=shade(ro+rd*(hit?t:floorT),-rd,hit);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    c=clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.);
    return pow(c,vec3(.454545));
}
void main(){
    vec2 offset=vec2(.237,-.196);
    fragColor=vec4(.5*(sampleView(gl_FragCoord.xy+offset)+sampleView(gl_FragCoord.xy-offset)),1);
}

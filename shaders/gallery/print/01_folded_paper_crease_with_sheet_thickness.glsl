#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-print-lib-01-folded-paper-crease-with-sheet-thickness
// Folded paper crease with sheet thickness
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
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

// Filmic fit by Krzysztof Narkowicz, see THIRD_PARTY_NOTICES.md.
uniform int uCamMode;
uniform int uLightMode;
const float PI=3.14159265,H=.0085,W=.67,B=1.84,A=.225,U=1.61;
float radius,angle,bow,pixel;
vec2 joint,axis,top,tip;
vec2 perp(vec2 v){return vec2(-v.y,v.x);}
float sq(float v){return v*v;}
void bend(){
    float phase=2.*PI*fract(uTime/3.);
    float lift=.5-.5*cos(phase);
    angle=.145+.469*lift+.24*clamp(uOpen,0.,1.);
    bow=.105+.058*lift+.022*sin(phase);
    radius=A/(PI-angle);
    axis=vec2(cos(angle),sin(angle));
    joint=vec2(0,H+radius);
    top=joint+radius*perp(axis);
    tip=top+U/bow*(axis*sin(bow)+perp(axis)*(cos(bow)-1.));
}
// Extruded circular sectors. Keep the nearest surface, including the
// annular end at the cut. Local s always measures neutral-axis distance.
struct Hit{float t;float s;float depth;vec3 n;bool cut;};
void panel(vec3 o,vec3 d,vec2 origin,vec2 ax,float R,float span,float start,inout Hit h){
    vec2 v=perp(ax);
    vec2 p=vec2(dot(o.xy-origin,ax),dot(o.xy-origin,v));
    vec2 r=vec2(dot(d.xy,ax),dot(d.xy,v));
    float zt=(W-o.z)/d.z;
    vec2 q=p+zt*r;
    float a=atan(q.x,q.y+R);
    float depth=length(q+vec2(0,R))-R;
    if(zt<h.t && abs(depth)<=H && a>=0. && a<=span)
        h=Hit(zt,start+R*a,depth,vec3(0,0,1),true);
    p.y+=R;
    float b=dot(p,r),k=dot(r,r);
    for(int i=0;i<2;i++){
        float signN=i==0?1.:-1.;
        float rad=R+H*signN;
        float det=b*b-k*(dot(p,p)-rad*rad);
        if(det<0.)continue;
        float t=(-b-signN*sqrt(det))/k;
        if(t>=h.t || abs(o.z+t*d.z)>W)continue;
        q=p+t*r;
        a=atan(q.x,q.y);
        if(a>=0. && a<=span)
            h=Hit(t,start+R*a,H*signN,vec3((ax*q.x+v*q.y)*signN/rad,0),false);
    }
}
Hit trace(vec3 o,vec3 d){
    Hit h=Hit(-o.y/d.y,0.,0.,vec3(0,1,0),false);
    float t=(2.*H-o.y)/d.y;
    vec3 p=o+t*d;
    if(p.x>=0. && p.x<=B && abs(p.z)<=W)
        h=Hit(t,-p.x,-H,vec3(0,1,0),false);
    t=(W-o.z)/d.z;
    p=o+t*d;
    if(t<h.t && p.x>=0. && p.x<=B && abs(p.y-H)<=H)
        h=Hit(t,-p.x,H-p.y,vec3(0,0,1),true);
    panel(o,d,vec2(0,H),vec2(-1,0),radius,PI-angle,0.,h);
    panel(o,d,top,axis,U/bow,bow,A,h);
    return h;
}
float shadow(vec3 p,vec3 l){
    vec2 v=normalize(tip-top);
    vec2 n=perp(v);
    float t=dot(top-p.xy,n)/max(.04,dot(n,l.xy));
    vec3 q=p+t*l;
    float s=dot(q.xy-top,v);
    float w=.34*max(.005,t);
    float dist=max(abs(q.z)-W,max(-s-radius,s-length(tip-top)));
    return smoothstep(-w,w,dist);
}
float fibres(vec2 uv){
    vec2 a=rot(.38)*uv;
    vec2 b=rot(-.85)*uv;
    return .42*noise2(a*vec2(92,490))+.32*noise2(b*vec2(130,520))+.26*noise2(uv*420.);
}
vec3 shade(vec2 xy){
    vec3 eye=normalize(vec3(-.39,.43,1));
    vec3 right=normalize(cross(vec3(0,1,0),eye)),up=cross(eye,right);
    vec3 target=uCamMode==1?vec3(.169,.140,.49):vec3(.855,.414+.125*clamp(uOpen,0.,1.),0.);
    vec3 o=target+4.*eye+xy.x*right+xy.y*up;
    Hit h=trace(o,-eye);
    vec3 p=o-eye*h.t;
    vec3 l=normalize(vec3(-.72,1.,-.59));
    if(uLightMode==2)l=normalize(vec3(-1,.21,.43));
    if(uLightMode==3)l=normalize(vec3(-.16,.55,-1));
    float pool=exp(-.43*sq(p.x-.32)-.33*sq(p.z+.6));
    if(p.y<.0001){
        float dist=length(max(vec2(max(-p.x,p.x-B),abs(p.z)-W),0.));
        // A rounded fold has a widening air gap as it leaves the contact line.
        float underTurn=clamp(-p.x/(radius+H),0.,1.);
        float gap=(radius+H)*(1.-sqrt(max(0.,1.-underTurn*underTurn)));
        float foot=length(max(vec2(max(-p.x-radius-H,p.x-B),abs(p.z)-W),0.))+gap;
        float ao=1.-.37*exp(-dist*17.)-.57*exp(-foot*102.);
        vec2 q=p.xz;
        float grain=.78+.24*cloud(q*8.)+.2*noise2(q*300.);
        return vec3(.155,.133,.12)*grain*ao*(.27+.73*pool)*(.35+.65*shadow(p,l)*smoothstep(0.,.012,foot));
    }
    vec2 uv=vec2(h.s,p.z);
    bool ink=h.depth>0. && !h.cut;
    vec2 mat=h.cut?vec2(h.s,h.depth):uv;
    float f=fibres(mat)-.5;
    float tooth=noise2(mat*vec2(349.,432.))-.5;
    float lint=smoothstep(.68,.90,noise2((rot(.29)*mat)*vec2(71,720)+tooth*.28));
    f+=.39*tooth+.42*lint;
    float stain=cloud(mat*12.)-.5;
    float stress=exp(-sq((h.s-.108)/.084));
    vec2 fissure=mat+vec2(.006*noise2(mat*34.)+.0016*noise2(mat*132.),0.);
    float craze=noise2(fissure*vec2(415,23))*.55+.29*noise2(mat*345.)+.16*noise2(mat*17.);
    float scar=stress*smoothstep(.60,.81,craze);
    vec3 base=vec3(.86,.695,.463);
    if(ink)base=mix(vec3(.009,.036,.097),base,.55*scar);
    if(ink && uLightMode==1)base=mix(vec3(.185),base,scar);
    if(h.cut)base*=.83-.35*exp(-sq((h.depth+tooth*.003)/.003))+.54*f;
    base*=1.+(ink?.28:.12)*stain+(ink?.46:.21)*f;
    vec3 n=h.n;
    vec3 tangent=vec3(n.y,-n.x,0.);
    float foil=0.;
    if(ink){
        // A stamped lunar device on the cover, in sheet coordinates.
        vec2 q=rot(-.53)*(uv-vec2(1.11,.018));
        float ring=length(q)-.335;
        float disk=length(q-vec2(.198,0))-.079;
        float mark=min(abs(ring)-.0031,disk);
        foil=1.-smoothstep(-pixel,pixel,mark);
        float seal=length(q+vec2(.085,0))-.171;
        vec2 grad=normalize(q+vec2(.085,0)+.00001)*exp(-sq(seal/.006));
        grad=rot(.53)*grad;
        n=normalize(n-.42*(grad.x*tangent+vec3(0,0,grad.y)));
        base*=.80+.20*smoothstep(-.006,.006,seal);
    }
    vec3 micro=normalize(n+(.28+.18*stress)*(tangent*f+vec3(0,0,noise2(mat*290.)-.5)));
    float key=max(0.,dot(micro,l));
    float access=1.;
    if(!ink && !h.cut){
        float opening=smoothstep(-.05,1.7,p.x);
        float side=exp(-max(0.,W-abs(p.z))/(.053+.24*max(p.x,0.)));
        access=.105+.43*opening+.39*side;
        key*=shadow(p,l);
    }
    vec3 c=base*(vec3(.28,.32,.39)*access+vec3(1.1,.99,.85)*key*(.24+.96*pool));
    if(h.cut)c+=base*vec3(.38,.33,.27);
    if(ink){
        vec3 refl=reflect(-eye,micro);
        float sheen=exp(-sq((refl.x+.46)/.47)-sq((refl.z+.84)/.53));
        c+=vec3(.033,.046,.066)*sheen*(.10+.90*pool);
        c=mix(c,vec3(.97,.59,.214)*(.22+.58*sheen+.31*f+1.55*exp(-sq((uv.y+.15+.65*refl.x)/.115))),foil);
    }
    return c;
}
void main(){
    bend();
    pixel=max(2.64/uResolution.x,1.91/uResolution.y)*(uCamMode==1?.39:1.+.14*clamp(uOpen,0.,1.));
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)*pixel;
    vec3 c=vec3(0);
    for(int i=0;i<4;i++){
        vec2 offset=rot(.463648)*vec2(i%2==0?-.28:.28,i<2?-.28:.28);
        c+=.25*shade(uv+pixel*offset);
    }
    c=clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.);
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(pow(c,vec3(.454545)),1.);
}

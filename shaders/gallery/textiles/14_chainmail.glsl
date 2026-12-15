#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-textiles-lib-14-chainmail
// Four-in-one mail | riveted and solid iron links on a suede backing.
// WebGL2: draw a fullscreen triangle with uResolution set to the framebuffer size.
precision highp float;
uniform vec2 uResolution;
out vec4 fragColor;
const float PI=3.14159265359;
const float TAU=6.28318530718;
float sat(float x) { return clamp(x,0.,1.); }
float sq(float x) { return x*x; }
float hash(vec2 p) {
    vec3 v=fract(p.xyx*vec3(.1031,.11369,.13787));
    v+=dot(v,v.yzx+19.19);
    return fract((v.x+v.y)*v.z);
}
float noise(vec2 p) {
    vec2 i=floor(p), f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
// Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
precision highp int;
uniform float uTime;

uniform int uCamMode;
uniform int uLightMode;
const float R=13., pitch=.815, gauge=.175;
float px,phase;
mat2 turn(float a){return mat2(cos(a),sin(a),-sin(a),cos(a));}
vec3 roll(vec3 p){
    p.z+=R;
    return vec3(R*atan(p.x,p.z),p.y,length(p.xz)-R);
}
// Local coordinates on a tangent plane, followed by alternating lean.
vec3 local(vec3 p,vec2 id){
    float a=id.x*1.2/R;
    p.z+=R;
    p.xz=turn(a)*p.xz;
    p.z-=R;
    p.y-=pitch*id.y;
    p.yz=turn(.65*(2.*mod(id.y,2.)-1.))*p.yz;
    return p;
}
// Upset lap and a peened head on alternate rows.
vec3 joint(vec3 v,vec2 id){
    v.xy=turn(.31*(hash(id+13.)-.5))*v.xy;
    return vec3(v.x,length(v.xy)-1.,v.z);
}
float wire(vec3 v,vec2 id){
    vec2 crossSection=vec2(length(v.xy)-1.,v.z);
    float d=length(crossSection)-gauge;
    if(mod(id.y,2.)>.5 && v.y<-.55){
        vec3 j=joint(v,id);
        float lap=(1.-smoothstep(.095,.365,abs(j.x)))*smoothstep(.55,.70,-v.y);
        vec2 scale=vec2(1.+.31*lap,1.-.40*lap);
        d=(length(j.yz/scale)-gauge)*scale.y;
        float pin=length(vec3(j.xy,(j.z-.095)*1.32))-.097;
        d=min(d,pin*.75);
    }
    return d;
}
vec3 scene(vec3 p){
    vec3 q=roll(p);
    vec3 h=vec3(q.z+.7802,0.,-50.);
    for(int i=0;i<2;i++){
        float b=float(i);
        float x=2.*floor(.5*(q.x/1.2-b)+.5)+b;
        float y=max(-2.-b,2.*floor(.5*(q.y/pitch-b))+b);
        for(int j=0;j<2;j++){
            vec2 id=vec2(x,y+2.*float(j));

            vec3 v=local(p,id);
            float d=wire(v,id);
            if(d<h.x)h=vec3(d,id);
        }
    }
    return h;
}
vec3 normalAt(vec3 p){
    vec2 e=vec2(.001,-.001);
    return normalize(e.xyy*scene(p+e.xyy).x+e.yyx*scene(p+e.yyx).x+
                     e.yxy*scene(p+e.yxy).x+e.xxx*scene(p+e.xxx).x);
}
float shadow(vec3 p,vec3 l){
    float s=1.,t=.016;
    for(int i=0;i<26;i++){
        float h=scene(p+l*t).x;
        s=min(s,mix(4.*h/t,1.,smoothstep(1.65,2.9,t)));
        if(h<.001||t>3.)break;
        t+=max(.012,h*.86);
    }
    return smoothstep(0.,1.,s);
}
// Interpolate adjacent planes so the oxide field wraps the entire wire.
float oxide(vec3 v){
    float z=floor(v.z);
    vec2 shift=vec2(17.,43.);
    return mix(noise(v.xy+z*shift),noise(v.xy+(z+1.)*shift),smoothstep(0.,1.,fract(v.z)));
}
vec3 draw(vec2 uv){
    vec3 eye=normalize(vec3(.23*sin(phase),-.29+.085*cos(phase),1.));
    vec3 right=normalize(cross(vec3(0,1,0),eye)),up=cross(eye,right);
    vec3 ro=vec3(.57,uCamMode==1?-2.03:-.51,0)+right*uv.x+up*uv.y+eye*5.;
    float t=(ro.z-1.)/eye.z;
    vec3 p,h;
    for(int i=0;i<96;i++){
        p=ro-eye*t;
        h=scene(p);
        if(h.x<.00065)break;
        t+=min(.3,.88*h.x);
    }
    vec3 n=normalAt(p);
    vec3 l=normalize(vec3(-.75+.42*cos(phase),.6,uLightMode==2?.12:uLightMode==3?-.42:1.));
    float sh=shadow(p+n*.005,l);
    float ao=1.;
    for(int k=1;k<=3;k++){
        float d=.069*float(k*k);
        ao-=.28*sat(1.-scene(p+n*d).x/d);
    }
    float key=sat(dot(n,l))*sh;
    float pool=.46+.68*exp(-.041*dot(p.xy+vec2(1.,.55),p.xy+vec2(1.,.55)));
    if(h.z< -10.){
        vec2 st=roll(p).xy;
        float nap=mix(noise(st*vec2(57.,96.)),.5,smoothstep(.9,2.,px*96.))
             +.55*mix(noise(turn(.43)*st*165.),.5,smoothstep(.65,2.2,px*165.));
        float grain=noise(st*2.8)+.51*noise(st*18.);
        return vec3(.122,.048,.025)*(.16+key)*ao*ao*pool*(.36+.45*nap+.36*grain);
    }
    vec3 v=local(p,h.yz);
    vec3 j=joint(v,h.yz);
    vec2 radial=normalize(v.xy);
    vec2 surface=v.xy+h.yz*4.;
    vec2 side=radial*(1.+v.z)+h.zy*3.;
    float crown=smoothstep(.045,.15,abs(v.z));
    vec3 metal=v+vec3(h.yz*2.,hash(h.yz));
    float scale=oxide(metal*5.)*.48+oxide(metal*21.)*.34+oxide(metal*49.)*.18;
    float grit=(mix(noise(side*79.),noise(surface*86.),crown)-.5)*(1.-smoothstep(.5,1.8,px*86.));
    float pit=smoothstep(.623,.79,scale+grit*.17+.13*(hash(h.yz+39.)-.5));
    float wear=smoothstep(.10,.16,length(v.xy)-1.);
    pit*=1.-.71*wear;
    vec2 tool=vec2(length(v.xy),v.z)+hash(h.yz);
    float score=(noise(tool*99.+radial*4.)-.5)*(1.-smoothstep(.45,1.65,px*99.));
    vec3 slope=vec3(noise(surface*18.),noise(surface*31.),noise(surface*21.+4.))-.5;
    n=normalize(n+.077*slope+(.045+.13*pit)*vec3(grit,score,noise(surface*73.)-.5));
    vec3 r=reflect(-eye,n);
    vec3 lookup=normalize(r+vec3(p.xy*.105,.0));
    float spec=exp(-5.*sq(length(lookup-l)))+.96*exp(-20.*sq(length(lookup-l)));
    vec3 env=mix(vec3(.092,.036,.018),vec3(.125,.165,.205),smoothstep(-.5,.85,r.z))+vec3(3.,2.7,2.3)*spec*sh;
    env+=vec3(1.26,1.49,1.85)*exp(-sq((lookup.x-.69+.23*lookup.y)*6.))*sat(lookup.z+.45);
    env+=vec3(.86,.57,.31)*exp(-sq((lookup.y+.83)*10.))*sat(.56-lookup.x);
    // Finite cone into the surrounding weave for blurred reflected neighbours.
    float vis=1.;
    for(int k=1;k<=5;k++){
        float travel=.046*float(k*k);
        float d=scene(p+n*.006+r*travel).x;
        vis=min(vis,smoothstep(-.14,.37,d/travel));
    }
    env=mix(vec3(.032,.031,.030)+.12*env,env,vis);
    float lap=mod(h.z,2.)*step(v.y,-.55);
    float pin=lap*(1.-smoothstep(.09,.098,length(j.xy)));
    float collar=lap*exp(-sq((length(j.xy)-.099)/.011));
    float seam=exp(-sq((abs(j.x+.19*j.y)-.169)/.012))*mod(h.z,2.)*step(v.y,-.55);
    vec3 tint=mix(mix(vec3(.48,.51,.54),vec3(.23,.135,.072),pit),vec3(.73,.39,.145),pin);
    return (.017+env*tint*pool)*ao*ao*(1.-.44*seam-.59*collar)*(.63+.6*scale+.26*grit+.19*score)*(1.-.35*pit);
}
void main(){
    phase=TAU*fract(uTime/3.);
    px=(uCamMode==1?3.3:8.25)/uResolution.y;
    vec2 uv=turn(-.27)*(gl_FragCoord.xy-uResolution*.5)*px;
    vec2 aa=vec2(.31,.153)*px;
    vec3 c=.5*(draw(uv+aa)+draw(uv-aa));
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1);
}

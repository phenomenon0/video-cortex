#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;
// Acoustic wedge micro-foam | https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-foams-lib-09-acoustic-wedge-micro-foam
// Hoskins hash, Narkowicz ACES fit, Quilez distance formulations and
// tetrahedral normal. See THIRD_PARTY_NOTICES.md and credit.md.
const float pitch=.23;
float alternate;
vec3 lamp;
float pixel;
vec3 hash33(vec3 p3) {
    p3 = fract(p3 * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yxx) * p3.zyx);
}
float noise3D(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);

    float n000 = hash33(i + vec3(0.0, 0.0, 0.0)).x;
    float n100 = hash33(i + vec3(1.0, 0.0, 0.0)).x;
    float n010 = hash33(i + vec3(0.0, 1.0, 0.0)).x;
    float n110 = hash33(i + vec3(1.0, 1.0, 0.0)).x;
    float n001 = hash33(i + vec3(0.0, 0.0, 1.0)).x;
    float n101 = hash33(i + vec3(1.0, 0.0, 1.0)).x;
    float n011 = hash33(i + vec3(0.0, 1.0, 1.0)).x;
    float n111 = hash33(i + vec3(1.0, 1.0, 1.0)).x;

    float nx00 = mix(n000, n100, f.x);
    float nx10 = mix(n010, n110, f.x);
    float nx01 = mix(n001, n101, f.x);
    float nx11 = mix(n011, n111, f.x);

    float nxy0 = mix(nx00, nx10, f.y);
    float nxy1 = mix(nx01, nx11, f.y);
    return mix(nxy0, nxy1, f.z);
}
vec3 acesToneMap(vec3 x) {
    const float a = 2.51;
    const float b = 0.03;
    const float c = 2.43;
    const float d = 0.59;
    const float e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

float join(float a,float b,float radius){
    float q=max(radius-abs(a-b),0.);
    return max(a,b)+.25*q*q/radius;
}
float flute(float x,float y){
    float d=abs(mod(x,pitch)-.115);
    // Rounded blade turnaround at both ends of the linear cut.
    d+=.125/.007*pow(max(.014-2.*d,0.),2.);
    d-=.125/.005*pow(max(.010-2.*(.115-d),0.),2.);
    return (y-.42+2.60869565*d)*.35796;
}
float field(vec3 p){
    vec2 a=abs(p.xz);
    float edge=join(a.x-.92,a.y-.92,.008);
    float box=join(edge,-p.y,.009);
    float w=flute(p.x,p.y);
    if(alternate>0.){
        float divider=min(max(-p.x,p.z),max(p.x,-p.z));
        float crossed=min(max(w,divider),max(flute(p.z,p.y),-divider));
        w=mix(w,min(crossed,p.y-.12),alternate);
    }
    return join(w,box,.004);
}
float cut(vec3 p){
    return field(p)+smoothstep(.0,.012,p.y)*(.0022*(noise3D(p*153.)-.5)+.0015*(noise3D(p*32.)-.5));
}
vec3 normalAt(vec3 p){
    vec2 s=vec2(1,-1);
    float e=.00085;
    return normalize(s.xyy*cut(p+e*s.xyy)+s.yyx*cut(p+e*s.yyx)+
                     s.yxy*cut(p+e*s.yxy)+s.xxx*cut(p+e*s.xxx));
}
float visibility(vec3 p,vec3 l,float width){
    float v=1.,t=.005;
    for(int i=0;i<54;i++){
        vec3 q=p+t*l;
        if(q.y>.42+width*t || t>7.)break;
        float d=max(q.y-.42,field(q));
        v=min(v,d/(width*t));
        if(v<.001)break;
        t+=max(.003,.82*d);
    }
    return smoothstep(0.,1.,v);
}
// Track three nearby bubble centres. Polymer concentrates along the
// junctions of three cells, with thinner films on two-cell boundaries.
vec3 cells(vec3 p){
    vec3 g=floor(p),u=p-g;
    vec3 f=vec3(9.);
    for(int z=-1;z<=1;z++)for(int y=-1;y<=1;y++)for(int x=-1;x<=1;x++){
        vec3 a=vec3(x,y,z);
        vec3 h=a+.08+.84*hash33(g+a)-u;
        float d=dot(h,h);
        f.z=min(f.z,max(f.y,d));
        f.y=min(f.y,max(f.x,d));
        f.x=min(f.x,d);
    }
    return sqrt(f);
}
float lattice(vec3 p){
    vec3 f=cells(p);
    float wall=f.y-f.x;
    float limb=length(f.yz-f.xx);
    return .36*exp(-85.*wall*wall)+1.35*exp(-22.*limb*limb);
}
vec3 foam(vec3 p,vec3 v){
    vec3 n=normalAt(p);
    vec3 l=normalize(lamp-p);
    vec3 q=p+n*.004;
    float sky=0.;
    for(int i=1;i<=5;i++){
        float t=.017*float(i*i);
        sky+=.2*clamp(field(q+n*t)/t,0.,1.);
    }
    float top=smoothstep(.115,.42,p.y);
    float access=mix(.18,1.,sky)*(.64+.36*top);
    float shadow=visibility(q,l,.235);
    float key=max(0.,dot(n,l)*.90+.10)*shadow;
    vec3 rim=normalize(vec3(-.56,.87,-.78));
    float edge=visibility(q,rim,.32)*max(dot(n,rim),0.);
    float velvet=pow(1.-clamp(dot(n,v),0.,1.),3.);
    vec3 light=vec3(.21,.26,.35)*access+vec3(.14,.125,.108)*sky*(1.-n.y);
    light+=vec3(1.85,1.73,1.55)*key*5.8/(1.+dot(lamp-p,lamp-p));
    light+=.19*max(n.z,0.)*sky;
    light+=vec3(.84,1.02,1.24)*edge;
    vec3 coord=p*173.;
    coord+=.32*(vec3(noise3D(coord*.65),noise3D(coord*.74+3.),noise3D(coord*.83+6.))-.5);
    float rib=lattice(coord);
    // The near lip screens the second layer as the key sweeps by.
    float deep=lattice(coord-v*.47)*exp(-.78*lattice(coord-v*.47+l*.36));
    float broken=noise3D(coord*2.2);
    float response=.41+(.25+.95*broken)*rib+.52*deep+.17*lattice(coord*2.25);
    float detail=1.-smoothstep(.4,1.3,pixel*173./max(.2,dot(n,v)));
    response=mix(.89,response,detail);
    response*=.84+.2*noise3D(p*17.)+.12*noise3D(p*51.);
    return vec3(.053,.056,.061)*response*light*(1.+velvet*.33)
        +vec3(.003)+.008*detail*broken*rib*rib*(edge+key);
}
vec3 bench(vec3 p){
    float d=length(max(abs(p.xz)-.92,0.));
    float contact=1.-.69*exp(-d*24.)-.25*exp(-d*4.);
    vec3 l=lamp-p;
    float shadow=visibility(p+vec3(0,.002,0),normalize(l),.22);
    vec3 c=vec3(.146,.163,.184)+vec3(.53,.465,.39)*shadow*4./(2.+dot(l,l));
    return c*contact*(.94+.085*noise3D(p*97.)+.035*noise3D(p*8.));
}
vec3 sampleScene(vec2 uv){
    bool closeUp=uCamMode==1;
    vec3 target=closeUp?vec3(.22,.285,.76):vec3(0,.165,.063);
    vec3 eye=normalize(vec3(.184,.94,1.));
    vec3 right=normalize(cross(vec3(0,1,0),eye));
    vec3 up=cross(eye,right);
    float dist=closeUp?3.4:12.;
    vec3 ro=target+eye*dist;
    vec3 rd=normalize((uv.x*right+uv.y*up)*pixel*uResolution.y-eye*dist);
    float floorT=-ro.y/rd.y;
    float t=(.423-ro.y)/rd.y;
    for(int i=0;i<512;i++){
        vec3 p=ro+t*rd;
        if(t>=floorT)return bench(ro+floorT*rd);
        float d=field(p);
        if(d<.002){
            d=cut(p);
            if(d<.00012)return foam(p,-rd);
            d*=.65;
        }else d-=.00185;
        t+=d;
    }
    return bench(ro+floorT*rd);
}
void main(){
    float phase=6.28318530718*fract(uTime/3.);
    lamp=vec3(-1.65*cos(phase),2.1+.52*sin(phase),.96+1.25*sin(phase));
    if(uLightMode==2)lamp=vec3(-2.65*cos(phase),.76,1.55);
    if(uLightMode==3)lamp=vec3(-1.8*cos(phase),1.24,-2.);
    alternate=smoothstep(0.,1.,uOpen);
    pixel=uCamMode==1?.43/uResolution.y:max(2.59/uResolution.x,2.13/uResolution.y);
    vec2 uv=(gl_FragCoord.xy-.5*uResolution)/uResolution.y;
    vec2 off=vec2(.24,-.19)/uResolution.y;
    vec3 c=.5*(sampleScene(uv+off)+sampleScene(uv-off));
    c=pow(.97*acesToneMap(c)+.0008,vec3(1./2.2));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}

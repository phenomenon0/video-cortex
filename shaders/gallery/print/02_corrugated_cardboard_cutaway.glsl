#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-print-lib-02-corrugated-cardboard-cutaway
// Corrugated cardboard cutaway
precision highp float;
precision highp int;
uniform vec2 uResolution;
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

vec2 pulpMat(vec2 uv){
    float height=0.,occlusion=0.;
    for(int sheet=0;sheet<3;sheet++){
        vec2 q=rot(.29+1.08*float(sheet))*uv*vec2(51.,105.)+float(sheet)*15.37;
        vec2 cell=floor(q),f=fract(q)-.5;
        for(int j=-1;j<=1;j++){
            vec2 id=cell+vec2(j,0);
            float seed=hash2(id+vec2(19.,37.));
            vec2 offset=vec2(.37*(seed-.5),.70*(hash2(id+81.)-.5));
            vec2 t=f-vec2(j,0)-offset;
            float s=clamp(t.x/(.16+.45*seed),-1.,1.);
            float dy=t.y-s*(hash2(id+9.)-.5)*.82-.085*sin(3.*s+seed*5.);
            float radius=(.044+.082*seed)*sqrt(max(0.,1.-s*s));
            float ribbon=clamp(1.-abs(dy)/max(.005,radius),0.,1.);
            height+=ribbon*(.58-hash2(id+43.));
            occlusion+=exp(-pow(abs((dy+.13)/.085),2.))*(1.-s*s)*.07;
        }
    }
    return vec2(height,occlusion);
}

uniform float uTime;
uniform int uCamMode, uLightMode;
uniform float uOpen;
const float TAU=6.283185307;
const vec2 size=vec2(1.28,.875);
float sq(float x){return x*x;}
float bend(float x){
    return .355+.775*x+.072*sin(8.*x+.2)+.046*sin(14.*x);
}
float lip(float x){
    return bend(x)
      +.084*(noise2(vec2(x*16.,4.))-.5)+.042*(noise2(vec2(x*51.,8.))-.5);
}
// Pressed ripple with modest lateral wander. Caliper measured along the normal.
vec3 roll(vec2 q){
    float a=TAU*q.x/.32+.124*sin(5.*q.x+q.y)+.056*sin(8.*q.y+q.x);
    float c=cos(a);
    float slope=-.071*sin(a)*(1.14-.42*c*c)*(TAU/.32+.62*cos(5.*q.x+q.y)+.056*cos(8.*q.y+q.x));
    return vec3(.071*c*(1.14-.14*c*c),sqrt(1.+slope*slope),c);
}
float field(vec3 p,out int part){
    float bound=max(abs(p.x)-size.x,abs(p.z)-size.y);
    vec3 f=roll(p.xz);
    float web=(abs(p.y-f.x)-.0045*f.y)*.48;
    float base=abs(p.y+.0825)-.007;
    float d=min(base,web);
    part=base<web?3:2;
    if(p.y>.041){
        float delta=lip(p.x)-p.z;
        float curl=clamp(1.-(bend(p.x)-p.z)/.255,0.,1.12);
        float rise=(.065+.016*sin(5.*p.x)+.038*uOpen)*curl*curl;
        float h=.0825+rise-.0014*(1.-f.z);
        float fringe=.0;
        if(abs(delta)<.06)fringe=.045*sq(noise2(vec2(p.x*174.,2.)))+.021*(noise2(vec2(p.x*417.,3.))-.5);
        float top=max(.54*(abs(p.y-h)-.007*(.21+.79*smoothstep(-.012,.037,delta))),max(-(delta+fringe)*.15,(-delta-.057)*.27));
        if(top<d){part=1;d=top;}
    }else d=min(d,.029);
    return max(d,bound);
}
float map(vec3 p){int part;return field(p,part);}
vec3 normalAt(vec3 p){
    vec2 e=vec2(.00042,0.);
    return normalize(vec3(map(p+e.xyy)-map(p-e.xyy),map(p+e.yxy)-map(p-e.yxy),map(p+e.yyx)-map(p-e.yyx))+vec3(0,1e-9,0));
}
float visibility(vec3 p,vec3 l){
    float t=.003,vis=1.;
    for(int i=0;i<60;i++){
        vec3 q=p+l*t;
        if(q.y>.19)break;
        float h=max(max(abs(q.x)-size.x,abs(q.z)-size.y),max((q.z-bend(q.x))*.38,
          .62*(abs(q.y-.0825-(.065+.016*sin(5.*q.x)+.038*uOpen)*sq(clamp(1.-(bend(q.x)-q.z)/.255,0.,1.12)))-.007)));
        if(q.y<.082){
            vec3 w=roll(q.xz);
            h=min(h,max(max(abs(q.x)-size.x,abs(q.z)-size.y),.48*(abs(q.y-w.x)-.0045*w.y)));
        }
        vis=min(vis,4.8*h/t);
        if(h<.0002)break;
        t+=max(.001,h);
    }
    return smoothstep(.0,.96,vis);
}
vec3 photo(vec2 uv){
    float a=TAU*fract(uTime/3.)-1.32;
    float yaw=.318+.145*sin(a),elev=.576+.162*cos(a);
    vec3 v=vec3(sin(yaw)*cos(elev),sin(elev),cos(yaw)*cos(elev));
    vec3 r=normalize(cross(vec3(0,1,0),v)),u=cross(v,r);
    vec3 aim=uCamMode==1?vec3(.225,.018,.68):vec3(0,-.034,.045);
    vec3 o=aim+6.*v,d=normalize(-6.*v+uv.x*r+uv.y*u);
    float floorT=(-.0895-o.y)/d.y;
    vec3 b=vec3(size.x,.25,size.y);
    vec3 lo=(-b-o)/d,hi=(b-o)/d;
    vec3 nearT=min(lo,hi),farT=max(lo,hi);
    float t=max(nearT.x,max(nearT.y,nearT.z)),end=min(floorT,min(farT.x,min(farT.y,farT.z)));
    int part=0;bool hit=false;
    for(int i=0;i<440;i++){
        if(t>end+.00001)break;
        float h=field(o+t*d,part);
        if(h<.00027){hit=true;break;}
        t+=.91*h;
    }
    vec3 p=o+(hit?t:floorT)*d;
    vec3 l=normalize(uLightMode==2?vec3(-1,.24,.14):uLightMode==3?vec3(.35,.53,-1):vec3(-.68,1.,.36));
    if(!hit){
        vec2 q=max(abs(p.xz)-size,0.);
        float dist=length(q);
        float s=dist>.95?1.:visibility(p+vec3(0,.001,0),l);
        float pool=.42+.65*exp(-.49*dot(p.xz+.55,p.xz+.55));
        float stone=.74+.42*cloud(p.xz*5.)+.12*noise2(p.xz*165.);
        return vec3(.058,.075,.091)*stone*pool*(.36+.64*s)*(.34+.66*smoothstep(.0,.11,dist));
    }
    vec3 n=normalAt(p);
    float shadow=part==1?1.:visibility(p+n*.0025,l);
    float cut=1.-smoothstep(.0002,.00155,min(size.y-abs(p.z),size.x-abs(p.x)));
    float delta=lip(p.x)-p.z;
    float tear=part==1?1.-smoothstep(.0,.045,delta+.018*(noise2(p.xz*90.)-.5)):0.;
    vec3 f=roll(p.xz);
    vec2 q=p.xz+vec2(.17,.62)*p.y;
    if(part==2)q.x=1.49*p.x-.015*sin(39.27*p.x);
    if(cut>.5)q=vec2(p.x+.72*p.z,p.y);
    vec2 pulp=pulpMat(q*.59);
    float grain=noise2(q*247.)-.5;
    float flecks=noise2(rot(.33)*q*vec2(49.,279.));
    float stock=.96+.54*(cloud(q*9.)-.5)+.46*grain+.22*(flecks-.5)+.79*(pulp.x-pulp.y);
    stock-=.39*smoothstep(.79,.98,flecks);
    vec3 paper=part==2?vec3(.377,.195,.099):vec3(.46,.241,.117);
    float gum=part==2?smoothstep(.948,.998,f.z)*smoothstep(.0,.022,p.y)*(.28+.72*noise2(p.xz*36.)):0.;
    paper=mix(paper,vec3(.78,.52,.29),gum*.52);
    paper=mix(paper,vec3(.88,.655,.41),max(tear,cut*.86));
    float mouth=exp(-max(0.,size.y-abs(p.z))*18.);
    float openSky=smoothstep(-.05,.16,-delta);
    float occ=1.;
    if(part!=1){
        occ=.13+.63*mouth+.65*openSky*(.54+.46*f.z);
        if(part==2&&n.y<0.)occ=.12+.69*mouth;
        if(part==3)occ*=.25+.75*smoothstep(.0,.08,f.x+.071);
        occ*=.57+.43*smoothstep(.0,.041,.0755+p.y);
    }
    occ=mix(min(1.,occ),1.,cut);
    vec3 ns=normalize(n+.115*vec3(grain,pulp.x-pulp.y,flecks-.5));
    float diffuse=max(0.,dot(ns,l));
    float sheen=pow(max(0.,1.-dot(n,v)),4.);
    vec3 ambient=mix(vec3(.26,.144,.076),vec3(.23,.245,.28),occ)*occ;
    vec3 color=paper*stock*(ambient+shadow*diffuse*vec3(1.04,.99,.94));
    color+=vec3(.09,.061,.032)*sheen*occ*(.6+tear);
    return color;
}
// Filmic curve by Krzysztof Narkowicz, see THIRD_PARTY_NOTICES.md.
void main(){
    float px=max(3.51/uResolution.x,2.45/uResolution.y)*(uCamMode==1?.389:1.);
    vec2 q=gl_FragCoord.xy-.5*uResolution;
    vec2 j=vec2(.24,.29);
    vec3 c=.5*(photo((q+j)*px)+photo((q-j)*px));
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1);
}

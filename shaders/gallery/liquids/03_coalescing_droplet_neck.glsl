#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-liquids-lib-03-coalescing-droplet-neck
// Coalescing sessile droplets on a brushed, ruled copper-alloy surface.
// uResolution in framebuffer pixels. Optional uTime in seconds; zero shows an intermediate stage.
precision highp float;
precision highp int;
uniform int uLightMode, uCamMode;
// Filmic curve by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
uniform vec2 uResolution;
uniform float uTime;
out vec4 fragColor;

float hash(vec2 v) {
    vec3 p=fract(v.xyx*vec3(.1031,.1030,.0973));
    p+=dot(p,p.yzx+33.33);
    return fract((p.x+p.y)*p.z);
}

float noise2(vec2 p) {
    vec2 i=floor(p), f=fract(p);
    f=f*f*(3.0-2.0*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.0),f.x),f.y);
}

float fbm(vec2 p) {
    mat2 octave=mat2(1.73,1.12,-1.12,1.73);
    float value=0.0, weight=.53;
    for(int i=0;i<4;i++){
        value+=weight*noise2(p); p=octave*p+vec2(9.4,17.1); weight*=.50;
    }
    return value;
}

float gauss(float v) { return exp(-v*v); }

float pixel() { return 2.0/min(uResolution.x,uResolution.y); }

vec2 screen() { return (gl_FragCoord.xy-.5*uResolution)*pixel(); }

float inside(float d) { return 1.0-smoothstep(-.65*pixel(),.65*pixel(),d); }

// Revolve a smooth envelope of two circular sections about the horizontal
// axis. Slice at y=0. Fit the scale and centroid to integrated cap segments.
float scale,center,d,k,b;
void setup(){
    float t=.5-.5*cos(6.283185307*(fract(uTime/3.)-.25));
    d=.827*(1.-t);
    k=.005+.172*t;
    b=.36+.08*t;
    scale=1.0003873+t*(-.11470539+t*(.16470772+t*(-.06076521+t*(.14871299+t*(-.35784743+t*.1559251)))));
    center=-.13281961+t*(.2833689+t*(-.21975729+t*(.00424464+t*(.2646457+t*(-.28002493+t*.08029996)))));
}
vec4 field(vec3 p){
    p=p/scale+vec3(center,.065,0);
    float diff=2.*p.x*d+b*b-.1936;
    float h=sqrt(diff*diff+k*k);
    float f=dot(p,p)+.25*d*d-.5*(.1936+b*b+h);
    return vec4(p.x-.5*d*diff/h,p.yz,f*scale);
}
float sdf(vec3 p){
    vec4 v=field(p);
    return v.w/(.50+sqrt(.25+max(v.w/scale,0.)));
}
float panel(vec3 r,vec3 a,vec2 size,float blur){
    a=normalize(a);
    vec3 u=normalize(cross(vec3(0,1,0),a));
    vec2 q=abs(vec2(dot(u,r),dot(cross(a,u),r)))/max(.01,dot(r,a))-size;
    return (1.-smoothstep(-blur,blur,max(q.x,q.y)))*smoothstep(.1,.4,dot(a,r));
}
vec3 room(vec3 r){
    vec3 c=mix(vec3(.012,.019,.034),vec3(.26,.45,.69),smoothstep(.04,.98,r.y));
    vec3 key=uLightMode==2?vec3(-1,.21,.12):uLightMode==3?vec3(-.22,.48,-1):vec3(-.85,1,.23);
    c+=vec3(25,34,46)*panel(r,key,vec2(.116,.53),.046);
    c+=vec3(6,10,14)*panel(r,key+vec3(.27,0,.45),vec2(.026,.48),.025);
    c+=vec3(18,12,7)*panel(r,vec3(.83,.44,-.69),vec2(.33,.068),.034);
    c+=vec3(1.6,2.9,4.6)*panel(r,vec3(-.1,.24,-1),vec2(.85,.038),.045);
    return mix(vec3(.19,.072,.029),c,smoothstep(-.25,.01,r.y));
}
float px;
vec3 plate(vec2 p,vec3 ray,bool wet){
    vec2 q=mat2(.928,-.373,.373,.928)*p;
    float age=fbm(q*3.8);
    float grain=noise2(q*vec2(7,350))-.5;
    float brush=noise2(q*vec2(3,95))-.5;
    float pits=noise2(q*417.)-.5;
    float slope=grain*.078+brush*.052+pits*.025;
    vec3 metal=mix(vec3(.91,.445,.255),vec3(.26,.19,.146),smoothstep(.49,.97,age));
    vec3 r=reflect(ray,normalize(vec3(slope*.3,1,slope)));
    float fan=gauss((r.x+.12+.24*p.x)/.31);
    float glow=gauss((p.x+.46+.38*p.y)/.58)*gauss((p.y+.34+slope*2.)/.77);
    if(uLightMode==3)glow=gauss(p.x/.53)*gauss((p.y+.95+slope*2.)/.86);
    if(uLightMode==2)glow=gauss((p.x+.85)/.39)*gauss((p.y+slope*2.)/1.1);
    vec3 c=metal*(.032+.28*glow+.046*fan+.042*age);
    c+=vec3(.14,.20,.28)*gauss((p.x+.73)/.64)*smoothstep(.25,1.4,-p.y);
    float scuff=0.;
    for(int j=0;j<3;j++){
        vec2 xy=mat2(.85,.527,-.527,.85)*q;
        q=xy;
        float row=floor(xy.y*32.);
        float w=abs(fract(xy.y*32.)-.23-.54*hash(vec2(row,8.)));
        scuff+=smoothstep(.74,.96,noise2(vec2(xy.x*6.,row)))*gauss(w/(.017+px*25.));
    }
    scuff*=.135;
    q=mat2(.928,-.373,.373,.928)*p;
    c*=1.+.33*grain+.19*brush+.32*pits+scuff;
    c+=vec3(.13,.095,.069)*scuff;
    float i=floor(q.x/.13+.5);
    float len=mod(i,5.)<.5?.26:.125;
    float cut=min(abs(q.y+.056)-.003,max(abs(q.x-.13*i)-.003,abs(q.y+.056-.5*len)-.5*len));
    float aa=px*(1.+.8*abs(p.y));
    c*=.085+.915*smoothstep(-aa,aa,cut);
    c+=metal*.26*gauss((cut-.0018)/(.001+aa))*.0017/(aa+.001);
    float foot=sdf(vec3(p.x,0,p.y));
    vec2 offset=uLightMode==3?vec2(.04,.18):uLightMode==2?vec2(.22,-.03):vec2(.111,.045);
    float shade=sdf(vec3(p.x-offset.x,0,p.y-offset.y));
    c*=.31+.69*smoothstep(-.09,.15,shade);
    c*=1.-.83*gauss(foot/.019);
    c+=metal*c*4.*(gauss((shade+.027)/.031)+.54*gauss((shade+.022)/.009))*smoothstep(.0,.074,foot);
    if(wet){
        vec3 n=normalize(field(vec3(p.x,.25,p.y)).xyz);
        float focus=gauss((n.x-.39)/.36)*gauss((n.z-.26)/.52);
        c+=metal*(.39*focus+.016)*(1.+.23*grain)*smoothstep(-.003,.007,cut);
    }
    return c;
}
// Specular return from the plate, filtered over its brushed microfacets.
vec3 bounce(vec3 p,vec3 dir){
    dir.y=-dir.y;
    float t=.0004;
    for(int i=0;i<48;i++){
        float h=-sdf(p+t*dir);
        if(h<.0001)break;
        t+=h;
    }
    vec3 n=normalize(field(p+t*dir).xyz);
    float cosI=clamp(dot(n,dir),0.,1.);
    vec3 r=normalize(1.333*(dir-n*cosI)+n*sqrt(max(.002,1.-1.777*(1.-cosI*cosI))));
    vec3 sky=mix(vec3(.008,.015,.027),vec3(.127,.25,.41),smoothstep(.52,1.,r.y));
    sky+=vec3(.45,.64,.88)*panel(r,vec3(-.85,1,.23),vec2(.23,.57),.38);
    sky+=vec3(.81,.53,.29)*panel(r,vec3(.83,.44,-.69),vec2(.39,.12),.28);
    return sky*smoothstep(.62,.76,cosI);
}
vec3 render(vec2 uv){
    vec3 target=uCamMode==1?vec3(.133,.139,0):vec3(.069,.092,0);
    vec3 eye=target+vec3(.63,1.78,3.22);
    vec3 f=normalize(target-eye),u=normalize(cross(f,vec3(0,1,0)));
    vec3 ray=normalize(f+(u*uv.x+cross(u,f)*uv.y));
    float end=-eye.y/ray.y;
    float t=length(eye)-1.04;
    for(int i=0;i<152;i++){
        float dist=sdf(eye+t*ray);
        if(dist<.00008 || t>=end)break;
        t+=dist;
    }
    vec3 p=eye+t*ray;
    if(t>=end || sdf(p)>.0003)return plate((eye+end*ray).xz,ray,false);
    vec3 n=normalize(field(p).xyz);
    vec3 rr=refract(ray,n,1./1.333);
    float path=-p.y/min(-.001,rr.y);
    vec3 sub=p+rr*path;
    vec3 seen=plate(sub.xz,rr,true);
    float wet=smoothstep(.0,.027,-sdf(sub));
    seen=seen*(.105+.69*wet)+wet*vec3(.53,.4,.33)*bounce(sub,rr);
    seen+=vec3(.003,.006,.009)*path;
    float F=.0204+.9796*pow(clamp(1.+dot(n,ray),0.,1.),5.);
    // The saddle compresses light cards to subpixel widths at first contact.
    // Filter against the axial second derivative of the implicit surface.
    float diff=2.*(p.x/scale+center)*d+b*b-.1936;
    float h=sqrt(diff*diff+k*k);
    float spread=px*d*d*k*k/(h*h*h*max(.025,length(field(p).xyz)));
    float resolved=1./(1.+270.*spread*spread);
    vec3 reflection=mix(vec3(.075,.09,.11),room(reflect(ray,n)),resolved);
    return mix(seen*exp(-vec3(.87,.18,.06)*path),reflection,F);
}
void main(){
    setup();
    px=max(2.03/uResolution.x,1.51/uResolution.y)*(uCamMode==1?.43:1.);
    vec2 q=gl_FragCoord.xy-.5*uResolution;
    vec2 j=vec2(.23,-.24);
    vec3 c=.5*(render((q+j)*px/3.733)+render((q-j)*px/3.733));
    c*=max(.4,1.-.12*dot(screen(),screen()));
    c=clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.);
    c=pow(c,vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1);
}

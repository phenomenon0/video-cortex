#version 300 es
precision highp float;
precision highp int;

uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;

out vec4 fragColor;
float hash11(float p) {
    p = fract(p * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return fract(p);
}

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float noise2D(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

// Jade wind tornado ribbons. Original study & look credits in credit.md,
// vfx_stylized/lib/09_jade_wind_tornado_ribbons.glsl.
// Hash without Sine by David Hoskins, ACES fit by Krzysztof Narkowicz.
const float TAU=6.283185307;
float t,px,spread,tilt;
bool neutral;
vec3 light;
float sq(float a){return a*a;}
float bell(float a){return exp(-a*a);}
float sat(float a){return clamp(a,0.,1.);}
float stroke(float d,float w,float aa){return 1.-smoothstep(w-aa,w+aa,abs(d));}
float wrap(float x){return fract(x+.5)-.5;}
float spine(float y){
    return (.095+.04*y)*sin(2.55*y-t+.55)*smoothstep(0.,1.1,y)+.04*y;
}
vec3 stage(vec2 p){
    vec2 q=vec2(p.x,-p.y/tilt);
    float r=length(q), a=atan(q.y,q.x+.00001);
    vec2 v=mat2(.94,.341,-.341,.94)*q*.85;
    vec2 uv=abs(fract(v)-.5);
    float grout=smoothstep(.484,.499,max(uv.x,uv.y));
    float grit=noise2D(q*19.)*.28+noise2D(q*4.)*.43+noise2D(q*81.)*.14;
    vec3 base=vec3(.017,.027,.051)*(.5+grit+.22*hash12(floor(v)))*(1.-grout*.65);
    base+=vec3(.17,.018,.017)*stroke(r-5.15,.022,.014);
    base*=.28+.72*bell(r/4.7);
    base*=1.-.58*bell(length(q+.85*light.xz)/1.3);
    base+=vec3(.003,.047,.042)*bell((r-.64)/.56)*(.4+grit);
    float shine=bell(q.x/(.25+.3*r))*bell(r/1.58);
    base+=vec3(.008,.16,.12)*(shine*(.28+grit)+.27*bell(r/1.2))*(neutral?.25:1.);
    for(int i=0;i<4;i++){
        float f=float(i),u=a+t+f*2.4;
        float w=.5+.5*sin(u+.32*sin(3.*u)+f);
        float d=r-spread*(.44+.18*f+.12*sin(u)+.054*cos(2.*u+t));
        base+=vec3(.17,1.,.64)*w*w*(stroke(d,.006+.042*w*w/(1.+f),px*2.)+.2*bell(d/.09));
    }
    return mix(base,vec3(.005,.01,.026),smoothstep(.7,2.75,p.y));
}
// A sheared orthographic camera. Solve x²+z²=(b+k*(y+tilt*z))²
// for both sides of a flaring sheet. Inverse height adds accelerating twist at the foot.
void sheet(inout vec3 c,vec2 p,float scale,float id,float side){
    float y=p.y;
    float x=p.x-spine(y);
    x+=.044*sin(y*8.-2.*t+id)*smoothstep(.1,1.,y);
    y+=.092*x*sin(2.1*y-t+id)+.024*sin(5.*x+2.*y-t);
    float k=.43*scale*spread;
    float b=scale*spread*(.092+.43*y-.15*sin(clamp(y,0.,2.7)*1.26));
    float m=1.-sq(k*tilt);
    float disc=b*b-m*x*x;
    if(b<=0. || disc<0.)return;
    float z=(b*k*tilt+side*sqrt(disc))/m;
    float h=y+tilt*z;
    float a=atan(z,x+.000001);
    float u=a+t;
    float rise=1.02*h+.91*log(1.+max(h,0.)*2.75);
    float flutter=.055*sin(2.*u+2.1*h+id)+.029*cos(3.*u-4.*h+t);
    float s=rise-a/TAU-t/TAU+id+flutter;
    float v=wrap(s);
    float tip=2.47+.16*sin(u+id*7.)+.09*sin(2.*u+h);
    float taper=smoothstep(-.035,.11,h)*(1.-smoothstep(tip-.54,tip,h));
    float w=(.177+.066*sin(u+id*4.-h*2.)+.045*cos(2.*u+h))*taper;
    if(id>.6)w*=.22*(.66+.56*sin(u+h));
    float aa=px*(1.35+.15/max(.012,sqrt(disc)));
    float alpha=stroke(v,w,aa)*smoothstep(0.,aa,w)*smoothstep(0.,px*2.,disc/max(.03,b));
    float q=v/max(.005,w);
    float facing=abs(z)/max(.01,b+k*tilt*z);
    vec3 n=normalize(vec3(cos(a),-.38+.28*q,sin(a)));
    float key=dot(n,light);
    float band=.25+.33*smoothstep(-.17,-.12,key)+.4*smoothstep(.53,.58,key);
    float fres=pow(1.-sat(facing),5.);
    float feather=sin(17.*v+u+id)+.5*sin(36.*v+2.*u)+.26*sin(97.*v-u);
    // Stretched pigment breaks and fine flow lines in unwrapped sheet coordinates.
    vec2 st=vec2(h*4.+sin(u),v*41.);
    float drift=noise2D(st*.41);
    float bristle=noise2D(st*vec2(1.,1.4)+drift*2.);
    float cut=(bristle-.5)*.16+drift*.32-.16+q+.19*feather+.25*sin(3.*u-h);
    vec3 jade=mix(vec3(.002,.046,.069),vec3(.008,.48,.23),smoothstep(-.62,-.55,cut));
    jade=mix(jade,vec3(.14,1.12,.54),smoothstep(.46,.51,cut));
    jade*=band*(side<0.?.32:1.)*(.72+.26*h);
    jade*=.77+.48*bristle;
    jade*=1.-.58*smoothstep(.48,.78,bristle)*smoothstep(.35,.57,drift);
    float vein=stroke(v+w*(.13+.16*sin(u+h)),.004,aa)*smoothstep(.38,.7,drift);
    jade+=vein*vec3(.24,.62,.32);
    float slash=stroke(v-w*.76,w*(.094+.09*cos(2.*u+h)),aa);
    slash+=stroke(v+w*.42,w*.021,aa)*smoothstep(-.1,.3,sin(u+h));
    jade+=vec3(.65,1.3,.91)*(slash+.38*fres)*(side<0.?.28:1.);
    jade=mix(jade,vec3(.002,.018,.034),.9*smoothstep(.83,.96,-q));
    if(id>.6){
        jade=mix(vec3(.018,.45,.35),vec3(1.2,1.8,1.45),smoothstep(-.52,-.32,q+.4*cos(u)));
        jade*=(.72+.26*cos(u))*(side<0.?.23:1.);
    }
    float opacity=1.-exp(-2.5/(.34+facing));
    c=mix(c,jade,alpha*opacity);
    if(!neutral)c+=vec3(.002,.053,.033)*bell(v/(w+.066))*taper*(id>.6?.34:1.)*smoothstep(0.,.07,disc);
}
void debris(inout vec3 c,vec2 p,float side){
    for(int i=0;i<42;i++){
        float f=float(i),seed=hash11(f+4.5);
        float life=fract(t/TAU+seed);
        float h=.12+2.27*life;
        float a=f*2.4-t-2.7*life+(i<10?.48:0.);
        float r=(.47+.41*h+.49*hash11(f+21.))*spread;
        vec2 pos=vec2(spine(h)+r*cos(a),h-tilt*r*sin(a));
        vec2 d=p-pos;
        float sz=(i<10?.115+.06*seed:i<15?.185:.022+.056*seed);
        sz*=smoothstep(0.,.13,life)*(1.-smoothstep(.84,1.,life));
        if(abs(d.x)+abs(d.y)>1.6*sz || sz<.001)continue;
        vec2 along=normalize(vec2(r*sin(a),.34+.165*cos(a)+.07*sin(3.*t+f)));
        vec2 q=vec2(dot(d,along),dot(d,vec2(-along.y,along.x)))/sz;
        float x=q.x;
        q.y-=.21*(x*x-.35);
        float width=(i<10?.365:i<15?.165:.295)*(.62+.38*sin(f+4.*t))*max(0.,1.-x*x);
        float aa=.74*px/sz;
        float edge=min(width-abs(q.y),1.-abs(x));
        float coverage=smoothstep(-aa,aa,edge)*smoothstep(0.,aa,width);
        float front=smoothstep(-.15,.15,sin(a));
        vec3 leaf=mix(vec3(.094,.36,.012),vec3(.63,1.15,.045),smoothstep(-aa,aa,q.y));
        float rib=abs(fract(3.5*(x-1.6*abs(q.y)))-.5);
        leaf*=.64+.42*sat(.65+x)+.27*stroke(rib,.045,.09);
        leaf+=vec3(.43,.39,.06)*stroke(q.y,.023,aa);
        if(i>=10)leaf=mix(vec3(.04,.57,.41),vec3(.86,1.45,1.05),smoothstep(-aa,aa,q.y));
        leaf=mix(vec3(.003,.028,.035),leaf,smoothstep(.001,.028+aa,edge));
        c=mix(c,leaf*(.45+.65*front),coverage*(side>0.?front:1.-front));
    }
}
void main(){
    t=TAU*(fract(uTime/3.)-.31);
    neutral=uLightMode==1;
    light=normalize(uLightMode==2?vec3(-1.,.21,.08):uLightMode==3?vec3(.2,.4,-1.):vec3(.58,.72,.65));
    spread=1.+.21*sat(uOpen);
    tilt=uCamMode==1?.34:.265;
    px=(uCamMode==1?1.49:3.75+.28*sat(uOpen))/max(1.,min(uResolution.y,.75*uResolution.x));
    vec2 p=(gl_FragCoord.xy-.5*uResolution)*px+ (uCamMode==1?vec2(-.18,1.53):vec2(0,1.36));
    vec3 c=stage(p);
    float h=p.y,x=p.x-spine(h);
    float foot=bell(x/.15)*bell(h/.062);
    c+=vec3(.12,.65,.31)*foot*(neutral?.22:1.);
    float glow=bell(x/max(.17,.37+.41*h))*smoothstep(-.35,.45,h)*(1.-smoothstep(1.76,3.1,h));
    c+=vec3(.003,.042,.054)*glow*(neutral?.19:1.);
    debris(c,p,-1.);
    sheet(c,p,1.27,.79,-1.);
    sheet(c,p,1.,0.,-1.);
    sheet(c,p,.67,.39,-1.);
    c+=vec3(.007,.109,.067)*bell(x/(.09+.16*max(0.,h)))*glow*(neutral?.2:1.);
    sheet(c,p,.67,.39,1.);
    sheet(c,p,1.,0.,1.);
    sheet(c,p,1.27,.79,1.);
    debris(c,p,1.);
    c=max(c,vec3(.003));
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    if(neutral)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}

#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-wear-lib-02-contact-wear-on-handled-high-spots
// Polished crown and worn ribs on a patinated brass drawer pull, mounted on oak.
// WebGL2 fullscreen pass. Set uResolution to drawing-buffer pixels.
precision highp float;
precision highp int;
uniform vec2 uResolution;
out vec4 fragColor;

float hash(vec2 p) {
    uvec2 cell=uvec2(ivec2(floor(p)));
    uint h=(cell.x+731u)*15485863u ^ (cell.y+1871u)*32452843u;
    h=(h^(h>>13u))*49979687u;
    h=(h^(h>>16u))*67867967u;
    return float((h^(h>>11u))>>8u)/16777216.;
}

float noise(vec2 p) {
    vec2 i=floor(p), f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}

mat2 rotate(float a) { return mat2(cos(a),sin(a),-sin(a),cos(a)); }

float fbm(vec2 p) {
    mat2 m=mat2(1.73,1.12,-1.12,1.73);
    vec2 a=m*p+11., b=m*a+7.;
    return .53*noise(p)+.265*noise(a)+.135*noise(b)+.07*noise(m*b);
}

// Filmic fit by Krzysztof Narkowicz. See THIRD_PARTY_NOTICES.md.
uniform float uTime;
uniform int uCamMode, uLightMode;
uniform float uOpen;
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
float edge(vec2 d,float b){
    d+=b;
    return min(max(d.x,d.y),0.)+length(max(d,0.))-b;
}
float relief(vec2 p){
    return edge(abs(p)-vec2(1.145,.218),.178);
}
float bead(float x){
    return clamp(round((x-.406)/.058),0.,2.)*.058+.406;
}
// Distance from a straight grip, quarter-circle centreline and vertical return.
float bow(vec3 p){
    vec2 d=vec2(abs(p.x)-.54,p.z-.30);
    float lateral=d.x<0.?d.y-.19:(d.y<0.?d.x-.19:length(d)-.19);
    return length(vec2(lateral,p.y));
}
vec2 hardware(vec3 p){
    float x=abs(p.x), z=p.z;
    float r=length(vec2(x-.73,p.y));
    float s=relief(p.xy);
    float plate=edge(vec2(s,abs(z-.026)-.026),.012);
    plate=min(plate,length(vec2(s+.029,z-.051))-.009);
    float a=max(bow(p)-(.081+.031*bell(x/.333)),.087-z);
    float h=length(p.yz-vec2(0,.49));
    float b=bead(x);
    float beadD=length(vec2(x-b,h-.081))-(.025+.003*step(.5,b));
    a=min(a,beadD);
    float foot=edge(vec2(r-.146,abs(z-.072)-.020),.009);
    foot=min(foot,edge(vec2(r-.117,abs(z-.105)-.017),.010));
    foot=min(foot,length(vec2(r-.083,z-.135))-.018);
    vec2 q=rotate(p.x<0.?-.51:.33)*vec2(x-.995,p.y);
    float screw=edge(vec2(length(q)-.058,abs(z-.056)-.023),.011);
    screw=max(screw,z-.08+2.6*dot(q,q));
    screw=max(screw,min(z-.061,.008-abs(q.y)));
    vec2 best=vec2(plate,1.);
    if(a<best.x)best=vec2(a,2.);
    if(foot<best.x)best=vec2(foot,3.);
    if(screw<best.x)best=vec2(screw,4.);
    return best;
}
vec3 normalAt(vec3 p){
    const vec2 k=vec2(1,-1);
    const float e=.00032;
    return normalize(k.xyy*hardware(p+k.xyy*e).x+k.yyx*hardware(p+k.yyx*e).x+
                     k.yxy*hardware(p+k.yxy*e).x+k.xxx*hardware(p+k.xxx*e).x);
}
vec3 light;
float shadow(vec3 p){
    float v=1., t=.005;
    for(int i=0;i<38;i++){
        float d=hardware(p+light*t).x;
        v=min(v,6.*d/t);
        t+=max(.003,d);
        if(v<.002||p.z+light.z*t>.61||t>2.) break;
    }
    return clamp(v,0.,1.);
}
vec3 oak(vec2 p,float vis){
    float drift=fbm(p*vec2(1.7,4.));
    float y=p.y+.061*drift+.005*noise(p*vec2(3,17));
    float band=y*12.+1.35*noise(vec2(p.x*.56,y*3.1))+.6*sq(p.x-.2);
    float ring=.5+.5*cos(6.283185*band);
    float fibre=noise(vec2(p.x*7.,y*320.));
    float pore=noise(vec2(p.x*56.,y*360.));
    float dark=smoothstep(.58,.87,pore)*(.18+.82*ring);
    float cut=fbm(vec2(3.*p.x,84.*y));
    float value=.4*drift+.34*cut+.22*fibre-.16*ring-.21*dark;
    vec3 base=mix(vec3(.043,.012,.006),vec3(.164,.066,.029),max(.02,value));
    float ao=smoothstep(-.02,.115,relief(p));
    float lamp=bell(length(p-light.xy*.81)*.94);
    return (base+vec3(.007,.008,.009))*(.18+.82*ao)*(.17+vis*(.16+.95*lamp));
}
vec3 room(vec3 p,vec3 r,float rough,float vis){
    vec3 h=normalize(r+.38*p);
    float w=.031+.43*rough;
    float strip=bell((h.y+.23*h.x+.42+.48*light.y)/w)*bell((h.x-.58*light.x)/.69);
    float sky=smoothstep(.24-w,.24+w,h.y-.21*h.x);
    float key=exp(-sq(dot(r-light,normalize(vec3(0,light.z,-light.y)))/(.073+.52*rough))
                  -sq(length(r-light)/(.45+rough)));
    vec3 col=vec3(.041,.035,.031)+vec3(.19,.24,.30)*sky;
    col+=vec3(1.15,.95,.73)*strip+vec3(3.9,3.6,3.2)*key*vis/(1.+5.*rough);
    col+=vec3(.46,.58,.75)*bell((h.x-.72)/(.085+w));
    return mix(vec3(.094,.043,.021),col,smoothstep(-.28,.12,r.z));
}
vec3 render(vec2 uv){
    vec3 view=normalize(vec3(.29,-1.04,1.));
    vec3 right=normalize(cross(vec3(0,1,0),view)),up=cross(view,right);
    vec3 target=uCamMode==1?vec3(.413,0,.45):vec3(0,0,.175);
    vec3 p=target+(right*uv.x+up*uv.y)*(uCamMode==1?.32:1.);
    p+=view*((.61-p.z)/view.z);
    vec2 hit=vec2(1);
    for(int i=0;i<105;i++){
        hit=hardware(p);
        if(hit.x<.00015||p.z<0.)break;
        p-=view*hit.x*.92;
    }
    bool metal=hit.x<.00015&&p.z>0.;
    if(!metal)p-=view*(p.z/view.z);
    vec3 n=metal?normalAt(p):vec3(0,0,1);
    float vis=shadow(p+.002*n);
    if(!metal)return oak(p.xy,vis);
    float ao=1.;
    for(int j=1;j<=4;j++){
        float t=.012*float(j*j);
        ao-=.28*max(0.,1.-min(hardware(p+n*t).x,p.z+n.z*t)/t);
    }
    ao=clamp(ao,.17,1.);
    float x=abs(p.x);
    vec2 uvw=p.xy+vec2(.36,.83)*p.z;
    if(hit.y==2.){
        // Unwrap by arc length down both bends and along the posts.
        vec2 d=vec2(x-.54,p.z-.30);
        float arc=d.x<0.?d.x:(d.y<0.?.2984513-d.y:.19*atan(d.x,d.y));
        float outside=d.x<0.?d.y-.19:(d.y<0.?d.x-.19:length(d)-.19);
        uvw=vec2(sign(p.x)*(.54+arc),.106*atan(p.y,outside));
    }
    vec2 mapUV=uvw+.011*vec2(noise(uvw*77.),noise(uvw*85.+9.));
    float blot=fbm(mapUV*11.);
    float crust=fbm(mapUV*54.);
    float fleck=noise(uvw*339.);
    float ox=.55*blot+.36*crust+.09*fleck;
    float pressure=0.;
    if(hit.y==2.){
        float thumb=bell((p.x+.028)/.363)*(.72+.6*max(0.,n.z));
        float ribs=smoothstep(.089,.107,length(p.yz-vec2(0,.49)))*smoothstep(.371,.39,x)*(1.-smoothstep(.54,.565,x));
        pressure=max(thumb,ribs*.78)+.28*bell((p.z-.49)/.135)*abs(n.y);
    }else if(hit.y==1.)pressure=.59*smoothstep(.052,.059,p.z)+.42*smoothstep(.82,1.,length(n.xy));
    else pressure=.3+.29*length(n.xy);
    float rubbed=smoothstep(.32,.74,pressure+1.45*(ox-.5));
    float green=smoothstep(.523,.71,1.-ox+.12*(1.-ao));
    float line=noise(uvw*vec2(24,558.));
    float scratch=smoothstep(.73,.93,noise((rotate(.22)*uvw)*vec2(21,418.)));
    float rough=mix(.45,.085,rubbed)+.08*(line-.5)+.11*scratch;
    vec3 slope=vec3(fleck-.5,line-.5,crust-.5)*mix(.22,.045,rubbed);
    vec3 ns=normalize(n+slope);
    vec3 r=reflect(-view,ns);
    vec3 patina=mix(vec3(.115,.062,.032),vec3(.039,.107,.089),green);
    vec3 brass=vec3(.86,.535,.227);
    vec3 spec=mix(patina*.92,brass,rubbed);
    spec=mix(spec,vec3(.94),pow(1.-clamp(dot(ns,view),0.,1.),5.)*.54);
    vec3 diffuse=mix(patina,brass*.041,rubbed)*(.21+.37*max(dot(ns,light),0.)*vis);
    vec3 c=diffuse+spec*room(p,r,rough,vis)*(.34+.66*vis);
    return c*ao*ao*(.65+.67*ox+.14*(line-.5)-.26*scratch);
}
void main(){
    float a=6.2831853*fract(uTime/3.);
    light=normalize(vec3(.99*sin(a),.54+.49*cos(a),1.));
    if(uLightMode==2)light=normalize(vec3(-1.,.31+.38*sin(a),.24+.07*cos(a)));
    if(uLightMode==3)light=normalize(vec3(.21+.28*sin(a),1.,.32+.08*cos(a)));
    vec2 res=max(vec2(1),uResolution);
    vec2 uv=rotate(.46)*(2.*gl_FragCoord.xy-res)/min(res.y,res.x*.75);
    vec2 delta=rotate(.46)*vec2(.48,-.37)/min(res.y,res.x*.75);
    vec3 c=.5*(render(uv+delta)+render(uv-delta));
    c=max(c,vec3(.004));
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.45455));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}

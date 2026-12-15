#version 300 es
// Metallic-flake clearcoat car paint | molded speed shape
// David Hoskins hash without sine, Inigo Quilez smooth minimum,
// Krzysztof Narkowicz ACES fit. See THIRD_PARTY_NOTICES.md and credit.md.
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime,uOpen;
uniform int uCamMode,uLightMode;
out vec4 fragColor;
float sq(float a){return a*a;}
float bell(float a){return exp(-a*a);}
float fillet(float a,float b,float k){return max(a,b)+.25*k*sq(max(0.,1.-abs(a-b)/k));}
float hash(vec2 p){
    vec3 q=fract(p.xyx*.1031);
    q+=dot(q,q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p){
    vec2 f=fract(p),i=floor(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
// A single draw with a rolled lower return and a continuous shoulder radius.
float outline(vec2 p){
    float w=.692-.037*p.x-.087*bell((p.x-.09)*2.35);
    vec2 q=abs(p/vec2(1.52,w));
    return .67*(pow(max(dot(q*q,q*q),1e-10),.25)-1.);
}
float shell(vec3 p){
    float x=p.x,y=p.y,z=abs(p.z);
    float sill=.205-.055*x+.055*x*x;
    float side=outline(p.xz)+.56*sq(y-sill)+.087*bell(y*14.);
    float spine=.515-.058*x-.063*x*x-.17*z*z;
    float glass=.33*exp(-sq(sq((x+.305)/.865))-.89*sq((x+.305)/.865)-sq(sq(z/.455))-.47*z*z);
    float ridge=.043*bell((z-.469+.047*x)*9.)*(.15+.85*bell((x-.81)*2.7));
    float top=y-spine-glass-ridge;
    return fillet(fillet(side,top,.168),-y,.042);
}
vec3 normalAt(vec3 p){
    vec2 e=vec2(.0007,0.);
    return normalize(vec3(shell(p+e.xyy)-shell(p-e.xyy),shell(p+e.yxy)-shell(p-e.yxy),shell(p+e.yyx)-shell(p-e.yyx)));
}
vec3 key;
float red,back,rake;
float strip(vec3 r,vec3 w,float span,float width,float edge){
    vec3 u=normalize(cross(w,vec3(1,0,0)));
    vec3 v=cross(u,w);
    float h=dot(r,w);
    vec2 uv=vec2(dot(r,v),dot(r,u))/max(.01,h);
    return smoothstep(.1,.32,h)*(1.-smoothstep(span*.58,span,abs(uv.x)))*
        (1.-smoothstep(width-edge,width+edge,abs(uv.y)))*(.32+.68*bell(uv.x))*(.16+.84*smoothstep(-width,width,uv.y));
}
vec3 studio(vec3 r,vec3 p){
    r=normalize(r+.19*p);
    float a=strip(r,key,1.62,.092,.023);
    float b=strip(r,normalize(vec3(-.6,.32,-1)),2.8,.139,.038);
    float c=strip(r,normalize(vec3(.1,.17,1)),2.1,.056,.018);
    float d=strip(r,normalize(vec3(.95,.24,-.28)),.58,.48,.06);
    return vec3(.048,.053,.065)*(.4+.6*r.y*r.y)+
        vec3(1.,.98,.95)*(a*17.*(1.-.77*back)+d*1.4)+
        vec3(.74,.88,1.)*(b*(6.+16.*back)+c*(4.+9.*rake))+
        vec3(.7,.87,1.)*bell((r.y-.46)*4.)*.63;
}
// Random platelet slopes sampled in solid space. Unresolved grains merge
// into the broad lobe. The light travels while all grain positions stay put.
vec3 grain(vec3 p){
    vec3 i=floor(p);
    vec2 seed=i.xy+vec2(.31831,1.73205)*i.z;
    return vec3(hash(seed),hash(seed+42.13),hash(seed-83.72));
}
float flakes(vec3 p,vec3 n,vec3 h,float scale,float footprint){
    vec3 q=p*scale;
    vec3 cell=floor(q),f=fract(q);
    float best=4.,second=4.;
    vec3 chosen=vec3(0);
    for(int i=-1;i<=1;i++)
    for(int j=-1;j<=1;j++)
    for(int k=-1;k<=1;k++){
        vec3 offset=vec3(i,j,k);
        vec3 site=cell+offset;
        vec3 d=offset+.11+.78*grain(site)-f;
        float r=dot(d,d);
        if(r<best){second=best;best=r;chosen=site;}
        else second=min(second,r);
    }
    vec3 tilt=grain(chosen+36.)-.5;
    vec3 m=normalize(n+.44*tilt);
    float glint=exp(485.*min(0.,dot(m,h)-1.));
    float fw=scale*footprint;
    float coverage=1.-smoothstep(.48,2.15,fw);
    float platelet=smoothstep(.015,.095+.22*fw,second-best);
    return coverage*(platelet*(.87+tilt.x*.73+glint*9.)-.64);
}
vec3 paint(vec3 p,vec3 v,float pixel){
    vec3 n=normalAt(p);
    float nv=clamp(dot(n,v),.001,1.);
    float fp=pixel/sqrt(nv);
    vec2 st=p.xy+vec2(.47,.91)*p.z;
    vec3 peel=vec3(noise2(st*59.),noise2(st*65.+13.),noise2(st*71.))-.5;
    vec3 r=reflect(-v,normalize(n+.005*peel));
    float f=.04+.96*pow(1.-nv,5.);
    vec3 l=normalize(key-.19*p);
    vec3 h=normalize(v+l);
    float nl=max(dot(n,l),0.);
    float broad=exp(36.*min(0.,dot(n,h)-1.));
    float glitter=flakes(p,n,h,315.,fp)+.65*flakes(p,n,h,538.,fp);
    vec3 face=mix(vec3(.005,.052,.28),vec3(.53,.009,.027),red);
    vec3 mid=mix(vec3(.002,.237,.271),vec3(.76,.053,.008),red);
    vec3 tint=mix(face,mid,smoothstep(.15,.72,1.-nv));
    float path=1./sqrt(1.-(1.-nv*nv)/2.25);
    tint*=exp(-vec3(1.6,1.2,1.1)*(path-1.))*(.25+.75*smoothstep(.02,.65,nv));
    vec3 rim=normalize(vec3(-.6,.32,-1));
    float fill=max(0.,dot(n,rim));
    float k=1.-.8*back;
    vec3 base=tint*(.067+.108*n.y+.315*nl*k+fill*(.34+back)+
        2.35*broad*k+1.48*exp(23.*min(0.,dot(n,normalize(v+rim))-1.)));
    base*=1.+.52*glitter;
    base+=mix(vec3(.27,.71,1),vec3(1,.32,.17),red)*max(glitter,0.)*.067*nl*k;
    float occlusion=.19+.81*smoothstep(.0,.136,p.y);
    return (max(base,vec3(.002))*(1.-f)+studio(r,p)*f)*occlusion;
}
vec3 floorColor(vec2 p){
    float dist=outline(p);
    float a=smoothstep(-.12,.26,outline(p+key.xz*.16));
    float contact=smoothstep(-.115,.08,dist);
    float pool=exp(-.24*sq(p.x+1.)-.58*sq(p.y+1.75));
    float grit=.93+.09*noise2(p*72.)+.045*noise2(p*14.)+.06*hash(p);
    return vec3(.097,.109,.123)*(.32+pool*(1.2+back))*grit*
        (.07+.93*contact)*(.21+.79*a)+vec3(.0018);
}
vec3 render(vec2 uv){
    vec3 eye=vec3(3.28,2.43,4.72),target=vec3(.09,.31,0.);
    float focal=2.31;
    if(uCamMode==1){eye=vec3(1.81,1.25,1.82);target=vec3(.58,.441,.38);focal=2.62;}
    vec3 w=normalize(target-eye),u=normalize(cross(w,vec3(0,1,0)));
    vec3 ray=normalize(w*focal+uv.x*u+uv.y*cross(u,w));
    float floorT=-eye.y/ray.y;
    float t=(.96-eye.y)/ray.y;
    vec3 col=vec3(0);
    bool hit=false;
    for(int i=0;i<155;i++){
        if(t>=floorT)break;
        vec3 p=eye+t*ray;
        float d=shell(p);
        if(d<.00009){hit=p.y>.00014;break;}
        t+=d*.49;
    }
    if(hit)col=paint(eye+t*ray,-ray,t/(focal*uResolution.y));
    else col=floorColor((eye+floorT*ray).xz);
    col*=1.-.31*dot(uv,uv);
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    return pow(clamp(col*(2.51*col+.03)/(col*(2.43*col+.59)+.14),.0009,.95),vec3(.45455));
}
void main(){
    red=clamp(uOpen,0.,1.);
    back=uLightMode==3?1.:0.;
    rake=uLightMode==2?1.:0.;
    float a=6.283185307*fract(uTime/3.)-2.513274;
    key=normalize(vec3(-.42+.78*sin(a),1.-.78*rake,.19+.58*cos(a)+rake));
    vec2 uv=gl_FragCoord.xy-.5*uResolution;
    vec2 jitter=vec2(.24,-.19);
    vec3 c=.5*(render((uv+jitter)/uResolution.y)+render((uv-jitter)/uResolution.y));
    fragColor=vec4(c+(hash(gl_FragCoord.xy)-.5)/255.,1.);
}

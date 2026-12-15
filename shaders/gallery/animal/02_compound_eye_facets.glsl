#version 300 es
// Hash adapted from David Hoskins, Hash without Sine. See THIRD_PARTY_NOTICES.md.
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-animal-lib-02-compound-eye-facets
// Lateral fly head. Filmic curve adapted from Krzysztof Narkowicz.
precision highp float;
uniform vec2 uResolution;
out vec4 fragColor;

float pixel(){ return 2.0 / min(uResolution.x, uResolution.y); }
vec2 screen(){ return (gl_FragCoord.xy - 0.5*uResolution)*pixel(); }
float sat(float x){ return clamp(x,0.0,1.0); }
float hash(vec2 p){
    vec3 q=fract(vec3(p.xyx)*vec3(.1031,.1030,.0973));
    q+=dot(q,q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p){
    vec2 i=floor(p), f=fract(p); f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float fbm(vec2 p){
    return .56*noise2(p)+.28*noise2(p*2.07+11.)+.16*noise2(p*4.13-5.);
}
mat2 turn(float a){ float c=cos(a),s=sin(a); return mat2(c,s,-s,c); }
uniform float uTime;
uniform int uCamMode,uLightMode;
float px;
vec3 light;
float sq(float x){return x*x;}
float gauss(float x){return exp(-x*x);}
const vec2 origin=vec2(-.365,.04),sizeEye=vec2(.982,1.155);
vec2 orbit(float a){return turn(-.23)*(sizeEye*vec2(cos(a),sin(a)));}
vec3 eyeSurface(vec2 e,vec2 p){
    float z=sqrt(max(.00001,1.-dot(e,e)));
    vec2 chart=turn(.31)*e*(34./(1.+z));
    chart+=.45*vec2(noise2(chart*.21),noise2(chart*.22+14.));
    vec2 cell=vec2(1.,1.7320508);
    vec2 a=mod(chart+.5*cell,cell)-.5*cell,b=mod(chart,cell)-.5*cell;
    vec2 q=dot(a,a)<dot(b,b)?a:b;
    vec2 id=round((chart-q)*vec2(2.,1.15470054));
    float random=hash(id+7.);
    float foot=max(length(dFdx(chart)),length(dFdy(chart)));
    float res=1.-smoothstep(.17,.6,foot);
    vec2 s=abs(q);
    float edge=.5-max(s.x,dot(s,vec2(.5,.8660254)));
    float groove=1.-smoothstep(.0,.055+.38*min(foot,.25),edge);
    vec3 n=normalize(vec3(turn(-.23)*(e/sizeEye),z*1.24));
    vec2 tilt=turn(-.54)*q;
    vec3 slope=vec3(tilt,0.)-dot(tilt,n.xy)*vec3(n.xy/(1.+n.z),1.);
    vec3 lens=normalize(n+res*(.42+.12*random+.08*groove)*slope);
    vec3 H=normalize(light+vec3(0,0,1));
    float glare=max(dot(lens,H),0.);
    float key=max(dot(light,n),0.);
    float pigment=fbm(e*4.7)+.21*(random-.5)*res;
    // Absorption is strongest where the observer looks down the receptor axes.
    float pupil=exp(-19.*dot(n.xy,n.xy));
    float grain=fbm(chart*13.);
    float mottling=fbm(chart*2.8+id);
    vec3 base=mix(vec3(.078,.004,.011),vec3(.54,.054,.009),sat(pigment+.31*e.y-.14));
    base*= (.16+.74*key+.18*dot(lens,light))*(1.-.8*pupil)*(.61+.44*mottling+.34*grain);
    vec2 inside=q+.21*turn(.54)*n.xy;
    float path=length(inside);
    base*=1.-.41*gauss(path*3.6)*res;
    base+=vec3(.104,.014,.002)*gauss((length(q+.16*turn(.54)*light.xy)-.36)*10.)*res*(.08+key)*(.4+mottling);
    // Long diffuser and a narrow secondary strip reflected in each cornea.
    vec3 R=reflect(vec3(0,0,-1),lens);
    vec3 U=normalize(cross(light,vec3(.24,1.,.1)));
    vec2 uv=vec2(dot(R,U),dot(R,cross(light,U)));
    float blur=.071+.95*min(foot,.3);
    float box=1.-smoothstep(.016,.046+blur,length(uv*vec2(.56,1.)));
    box*=.75+.25*gauss((uv.x+.035)*17.);
    float strip=gauss((uv.y-.152)/(.021+.5*blur))*gauss(uv.x*5.);
    vec3 col=base+vec3(.055,.082,.135)*pow(glare,31.);
    col+=vec3(1.,.91,.75)*(1.53*box+.36*strip)*(1.-.95*groove)*smoothstep(.72,.95,dot(R,light))*(.4+.55*random)*res;
    col+=vec3(.035,.096,.15)*pow(max(dot(lens,normalize(vec3(.9,.45,.6))),0.),38.);
    col*=1.-.66*mix(.12,groove,res);
    // An interfacetal sensillum is shared by the three adjoining lenses.
    vec2 h=chart-vec2(0.,.57735027);
    a=mod(h+.5*cell,cell)-.5*cell;
    b=mod(h,cell)-.5*cell;
    vec2 v=dot(a,a)<dot(b,b)?a:b;
    vec2 vid=round((h-v)*vec2(2.,1.15470054));
    float seed=hash(vid+25.);
    vec2 dir=turn(.54)*(.17*n.xy+vec2(.09,-.231))+.11*(vec2(hash(vid),hash(vid+5.))-.5);
    float t=sat(dot(v,dir)/max(.0001,dot(dir,dir)));
    float l=length(v-dir*t);
    float hair=(1.-smoothstep(.006,.038+.48*foot,l))*(1.-.72*t*t)*res*step(.68,seed);
    col*=1.-.64*gauss(length(v)*16.)*step(.68,seed)*res;
    col=mix(col,vec3(.007,.003,.002)+vec3(.18,.104,.042)*gauss((l-.013)*160.)*key,hair);
    return col*(.44+.56*smoothstep(0.,.27,z));
}
void hair(inout vec3 c, vec2 p,vec2 root,vec2 axis,float w,float bend){
    float l=length(axis);
    vec2 d=axis/l;
    vec2 v=p-root;
    float t=sat(dot(v,d)/l);
    float x=dot(v,vec2(-d.y,d.x))-bend*t*(1.-t);
    float dist=length(vec2(x,dot(v,d)-l*t));
    float width=w*(1.-.94*t);
    float alpha=sat(.5+(width-dist)/px)*sat(2.*width/px);
    float socket=length(v)/(w*2.4);
    c*=1.-.76*gauss(socket);
    c+=vec3(.12,.081,.042)*gauss((socket-1.)*3.)*sat(.5+v.y/w);
    c*=1.-.45*gauss((x+.016*t)/(.005+.012*t))*(1.-t)*smoothstep(0.,.03,dot(v,d));
    vec3 shaft=vec3(.012,.007,.004)+vec3(.33,.26,.16)*gauss((x+.6*width)/(.25*width+.23*px))*(.22+.78*t);
    c=mix(c,shaft,alpha);
}
void main(){
    float phase=6.2831853*fract(uTime/3.);
    light=normalize(vec3(-.32+.84*sin(phase),.55+.34*cos(phase),.68));
    if(uLightMode==2) light=normalize(vec3(-1.,.26,.12));
    if(uLightMode==3) light=normalize(vec3(.84,.72,-.52));
    float zoom=uCamMode==1?.32:1.;
    px=pixel()*zoom;
    vec2 p=screen()*zoom+(uCamMode==1?vec2(-.27,.21):vec2(0));
    vec2 e=turn(.23)*(p-origin)/sizeEye;
    float r=length(e);
    vec3 shell=eyeSurface(e,p);
    vec3 col=mix(vec3(.006,.021,.029),vec3(.17,.29,.19),sq(fbm(p*2.+7.)));
    float f=fbm(p*78.);
    float boundary=p.x-1.05+.46*sq(p.y+.18)+.066*sin(6.*p.y);
    boundary+=.007*(f-.5);
    float ridge=r-1.+.006*(f-.5);
    float fold=boundary+.21+.054*sin(7.*p.y);
    vec3 normal=normalize(vec3(.46+exp(8.*min(boundary,0.))-.62*gauss((ridge-.05)*11.),p.y,.62));
    float power=.18+.78*max(dot(light,normal),0.);
    float dust=fbm(vec2(r*24.,p.y*16.))+.18*(f-.5);
    vec3 face=mix(vec3(.016,.018,.021),vec3(.28,.185,.082),smoothstep(.05,.96,dust+.16*sin(14.*ridge)));
    float shade=power*(1.-.86*gauss(fold*25.))*(.12+.88*smoothstep(.0,.13,ridge));
    face*=shade;
    face+=vec3(.35,.15,.045)*power*gauss((ridge-.031)*92.)*(.25+f);
    // Short reclining pile follows the orbital contour.
    vec2 pile=vec2(r*48.,atan(e.y,e.x+.0001)*90.);
    pile.y+=.84*noise2(p*21.)+.63*pile.x;
    for(int i=0;i<3;i++){
        vec2 tile=pile+float(i)*vec2(.321,2.72);
        vec2 id=floor(tile);
        float h=hash(id);
        vec2 d=fract(tile)-vec2(.5,.16+.67*hash(id+19.));
        float line=gauss((d.y+.55*d.x*(h-.5))*6.)*(1.-smoothstep(.18,.5,abs(d.x)));
        face+=shade*vec3(.29,.25,.17)*line*h*smoothstep(.04,.08,ridge);
    }
    col=mix(col,face,1.-smoothstep(-px,px,min(boundary, ridge-.04)));
    col=mix(col,shell,1.-smoothstep(-px,px,ridge));
    if(abs(boundary)<.11){
        float row=floor(p.y*85.);
        for(int i=-2;i<=5;i++){
            float id=row+float(i);
            float h=hash(vec2(id,37.));
            float y=(id+h)/85.;
            float x=1.05-.46*sq(y+.18)-.066*sin(6.*y);
            hair(col,p,vec2(x-.011,y),vec2(.017+.029*h,-.019-.037*h),.0018,.014);
        }
    }
    if(r>.97){
        for(int i=0;i<48;i++){
            float j=float(i),h=hash(vec2(j,12.));
            float a=-1.6+(j+.55*h)*.074;
            vec2 rad=orbit(a);
            vec2 root=origin+rad*(1.055+.026*h);
            hair(col,p,root,turn(.22+.55*h)*rad*(.063+.14*h),.002+.005*h,.064*h);
        }
    }
    vec2 ped=(p-vec2(.792,.474))/vec2(.119,.095);
    float pr=length(ped);
    col*=1.-.8*gauss(pr*.81);
    col=mix(col,vec3(.17,.072,.021)*(.24+power)*(.38+f)*(.38+.62*gauss((pr-.6)*5.)),1.-smoothstep(.98,1.02,pr));
    vec2 an=turn(-.46)*(p-vec2(.89,.35))/vec2(.112,.176);
    float ar=length(an);
    vec3 anorm=normalize(vec3(an,sqrt(max(.001,1.-ar*ar))));
    vec3 amber=vec3(.23,.074,.018)*(.11+max(dot(anorm,light),0.))*(.23+1.2*f)*(.45+.65*noise2(vec2(an.x*84.,an.y*18.)));
    col*=1.-.78*gauss(length(an+vec2(.48,.46))*.72);
    col=mix(col,amber,1.-smoothstep(.98,1.02,ar));
    if(ar<1.85)for(int i=0;i<54;i++){
        float j=float(i);
        vec2 a=turn(j*2.4+.18*hash(vec2(j,7.)))*vec2(sqrt(j/54.),0.);
        vec2 base=vec2(.89,.35)+turn(.46)*(a*vec2(.112,.176));
        hair(col,p,base,turn(.46)*(a*.029+vec2(.007,-.039)),.00165,.009);
    }
    vec2 root=vec2(.93,.415),axis=vec2(.235,.41);
    hair(col,p,root,axis,.009,.083);
    for(int j=1;j<11;j++){
        float t=(float(j)+.35*hash(vec2(j,21.)))/11.;
        vec2 pt=root+t*axis+.083*t*(1.-t)*normalize(vec2(-axis.y,axis.x));
        hair(col,p,pt,vec2(.15,.08)*(1.1-t),.003,.023);
        hair(col,p,pt,vec2(-.039,.16)*(1.1-t),.0025,.015);
    }
    col=max(col,vec3(.003));
    col=clamp((col*(2.51*col+.03))/(col*(2.43*col+.59)+.14),0.,1.);
    col=pow(col,vec3(.454545));
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1.);
}

#version 300 es
// Credits: https://github.com/gokayfem/glsl-studies/blob/main/credit.md#shader-animal-lib-13-fish-scales
// Fish scales
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
out vec4 fragColor;

const float TAU = 6.28318530718;
mat2 rot(float a) { return mat2(cos(a),sin(a),-sin(a),cos(a)); }
// randCell uses the two multiply/xorshift rounds of Austin Appleby’s public-domain
// fmix32 from MurmurHash3: https://github.com/aappleby/smhasher/blob/master/src/MurmurHash3.cpp
float randCell(vec2 id) {
    uvec2 k=uvec2(ivec2(floor(id)));
    uint b=(k.x*1664525u+1013904223u) ^ (k.y*747796405u);
    b=(b^(b>>16u))*2246822519u;
    b=(b^(b>>13u))*3266489917u;
    return float(b>>8u)*(1./16777216.);
}
float field(vec2 p) {
    vec2 k=floor(p), s=fract(p);
    s=s*s*(3.-2.*s);
    return mix(mix(randCell(k),randCell(k+vec2(1,0)),s.x),
               mix(randCell(k+vec2(0,1)),randCell(k+1.),s.x),s.y);
}
float stone(vec2 p) {
    mat2 octave=mat2(1.82,1.07,-1.07,1.82);
    float v=.55*field(p);
    p=octave*p+8.3; v+=.26*field(p);
    p=octave*p+5.7; v+=.13*field(p);
    return v+.06*field(octave*p);
}
float pixel() { return 2./min(uResolution.x,uResolution.y); }
float inside(float d,float w) { return 1.-smoothstep(-w,w,d); }

uniform int uCamMode;
uniform int uLightMode;
uniform float uOpen;
float sq(float x){return x*x;}
float bell(float x){return exp(-x*x);}
// Scattered pigment cells. Jitter and the largest footprint fit within a cell.
float cells(vec2 uv,float width){
    vec2 id=floor(uv);
    float k=randCell(id);
    vec2 d=fract(uv)-.5+.39*(vec2(randCell(id+53.),randCell(id-8.))-.5);
    float radius=.072+.18*k;
    float edge=clamp(width,.025,.305-radius);
    return inside(length(d)-radius,edge)*smoothstep(.02,.37,k);
}
float phase;
vec3 lightDir;
vec3 flank(vec2 p,float px){
    vec2 b=rot(-.212)*p;
    float x=b.x;
    float R=.934+.15*x-.096*x*x;
    float v=(b.y+.046*x*x)/R;
    vec3 water=mix(vec3(.004,.014,.022),vec3(.044,.158,.167),stone(p*2.+2.)*(.69+.32*p.y));
    if(abs(v)>1.)return water;
    float a=asin(clamp(v,-1.,1.)),z=sqrt(max(.0001,1.-v*v));
    vec3 N=normalize(vec3(-(.15-.192*x)*z+.092*x*v,v,z));
    vec3 T=vec3(0,z,-v);
    vec3 X=cross(T,N);
    vec3 H=normalize(lightDir+vec3(0,0,1));
    vec2 q=vec2(5.45*(x-.127*a*a),5.53*a+.28*sin(x*2.6)+.38*a*a*a);
    q+=.24*(vec2(field(q*.52),field(q*.43+2.))-.5);
    float grit=field(rot(.646)*q*57.)-.5;
    float cloud=stone(q*vec2(.53,.91));
    float dorsal=smoothstep(-.22,.56,a+.39*(cloud-.5));
    float stripe=bell((q.y-.2+cloud*.53)*1.52);
    vec3 skin=mix(vec3(.5,.47,.36),vec3(.032,.165,.149),smoothstep(-.78,.4,a+.3*(cloud-.5)));
    skin=mix(skin,vec3(.007,.027,.044),smoothstep(.29,1.36,a+cloud*.42));
    skin*=1.-stripe*.59;
    float mott=stone(q*4.3);
    float spots=smoothstep(.59,.71,cloud+.36*(mott-.5)+.11*grit)*dorsal;
    float dust=cells(rot(.91)*q*9.5+vec2(mott,field(q*5.))*1.47,px*29.);
    float grains=cells(rot(-.26)*q*22.,px*60.);
    float aa=min(.061,px*4.1/max(z,.19));
    vec3 surf=skin*.2;
    for(int j=-1;j<=2;j++){
        float col=floor(q.x/.51)+float(j);
        float offset=.5*mod(col,2.);
        float row=floor(q.y-offset+.5);
        for(int i=-1;i<=1;i++){
            vec2 id=vec2(col,row+float(i));
            float k=randCell(id+8.),m=randCell(id+19.);
            vec2 s=q-vec2(.51*col,id.y+offset)-.096*(vec2(k,m)-.5);
            vec2 e=s/vec2(.75+.063*m,.656+.054*k);
            float r=length(e)+.024*(mott-.5)+.005*grit;
            if(r>1.2)continue;
            surf*=1.-.61*bell(max(0.,r-1.)/.092);
            if(r>1.+aa)continue;
            float edge=bell((r-.966)/.037);
            float f=length(e-vec2(.11,.08*k));
            float angle=atan(e.y,-e.x+.00001);
            float ray=field(vec2(angle*16.+m*41.,f*2.));
            float growth=sin(94.*f+7.*field(e*2.+k)+ray*2.)*(1.-smoothstep(.012,.035,aa));
            float pigment=field(rot(k*5.)*s*14.+id*14.);
            float flecks=(.32*pigment+.73*dust+.49*grains)*smoothstep(.18,.71,mott+.36*pigment);
            vec2 slope=vec2(.19*e.x+.16*(k-.5),.176*e.y+.17*(m-.5));
            slope+=e*(.105*edge+.022*growth+.055*(ray-.5))+.085*vec2(mott-.5,pigment-.5);
            vec3 n=normalize(N+X*slope.x+T*slope.y);
            float key=max(0.,dot(n,lightDir));
            float nh=clamp(dot(n,H),0.,1.);
            float sheen=pow(nh,35.)*.46+pow(nh,230.)*1.65;
            vec3 reflected=reflect(vec3(0,0,-1),n);
            // Narrow reflected skylight, fragmented by the tilt of each lamella.
            float sky=bell((reflected.y-.65-.13*sin(phase)-.31*reflected.x)/.087);
            float wet=sky*smoothstep(.14,.54,n.z)*(.09+1.02*pow(max(0.,1.-abs(reflected.x+.41-.34*sin(phase))),4.));
            vec3 nacre=.58+.39*cos(vec3(.3,2.22,4.35)+4.*dot(n,lightDir)+2.9*a+1.6*k+.62*ray);
            nacre=mix(nacre,vec3(.88,.97,1.),.34);
            float melanin=(1.-.83*spots)*(1.-(.16+.52*dorsal)*min(1.32,flecks))*(1.-.51*bell((r-.85)/.123)*(.44+dorsal));
            vec3 plate=skin*(.64+.74*k)*(.28+.76*key)*(.59+.83*cloud);
            plate+=nacre*(.037+.13*key+sheen)*(.38+.86*m)*(1.-.75*dorsal);
            plate*=melanin*(.78+.31*ray+.093*growth+.22*grit+.18*(pigment-.5));
            plate+=vec3(.74,.92,1.)*(wet*(.44+.74*grit+.38*ray)+(.012+.24*key*key+.54*pow(nh,360.))*edge*(.22+ray)*max(0.,-.58*e.x+.62*e.y));
            plate+=nacre*.16*bell((r-.922)/.012)*key*key*ray;
            if(id.y==0. && offset==0.){
                float d=length((s+vec2(.39,.035*(k-.5)))*vec2(1.,1.65));
                plate*=1.-.92*bell(d/.042);
                plate+=.048*bell((d-.054)/.014);
            }
            plate=mix(plate,surf+.025*nacre,.46*smoothstep(.88,1.,r));
            surf=mix(surf,plate,inside(r-1.,aa));
        }
    }
    float g=x-(.944+.36*v*v-.08*v+.016*sin(8.*v));
    surf*=1.-.84*bell(min(g,0.)/.051);
    vec3 cheek=mix(vec3(.41,.32,.169),vec3(.015,.084,.088),smoothstep(-.52,.56,v));
    cheek*=.64+.53*cloud+.21*grit+.24*mott;
    float fold=g+.058*v+.017*cloud;
    cheek*=.39+.59*smoothstep(0.,.147,g)+.3*mott;
    cheek+=vec3(.62,.77,.69)*(.35*bell((g-.023)/.013)+.31*bell((fold-.15)/.056))*(.38+.75*cloud+.28*grit);
    cheek+=vec3(.25,.44,.45)*bell((v-.29+g*.68+.1*cos(phase))/.126)*(.58+mott);
    cheek*=1.-.49*dust*dorsal*smoothstep(.31,.66,mott);
    surf=mix(surf,cheek,smoothstep(-px,px,g));
    // Project a swept, flexible fan from a fixed insertion behind the operculum.
    for(int pass=0;pass<2;pass++){
        vec2 f=b-vec2(.876,-.205);
        float t=clamp(-f.x/.85,0.,1.);
        if(pass==0) f+=vec2(-.037,.164)*t*(1.+.32*cos(phase));
        t=-f.x/.85;
        if(t<-.12||t>1.16)continue;
        float u=clamp(t,0.,1.);
        float bend=phase-1.3*u;
        float w=.077+u*(.224+.056*sin(bend));
        float fan=(f.y+.31*u-.082*sin(3.14*u)-.14*u*sin(bend))/w;
        float ribs=(fan+1.)*6.5+.32*u*u+.15*sin(7.*fan+2.*u)+.12*sin(12.*fan-u);
        float stalk=exp(-sq((t-.012-.026*fan)/.139)-sq(fan*.72));
        float channel=fract(ribs+.5)-.5;
        float tip=.919-.28*fan*fan+.238*fan+.012*cos(TAU*ribs)+.023*sin(fan*12.);
        float d=max(max(-t-.054*(1.-fan*fan),t-tip),w*(abs(fan)-1.));
        if(pass==0){surf*=1.-.69*inside(d,.012+.081*u);continue;}
        float branch=.224*smoothstep(.33+.06*sin(floor(ribs+.5)*7.),.82,u);
        float rib=bell((abs(channel)-branch)*(6.+7.*u));
        float joints=.72+.22*smoothstep(.05,.27,fract(31.*t+.41*floor(ribs+.5)+.28*fan));
        float glow=.52+.37*cos(ribs*TAU+1.5*sin(bend))+.21*mott;
        float hue=.5+.5*sin(12.*fan+1.2*u);
        vec3 fin=mix(surf*vec3(.98,.69,.44),vec3(.086,.024,.007),.68-.52*u+.12*hue);
        fin+=vec3(.41,.163,.036)*(.21*glow+rib*joints*(.45+.62*glow))*(.61+.49*hue+.22*grit);
        vec3 joint=vec3(.108,.042,.013)*(.25+.64*cloud+.34*grit+.38*mott);
        joint+=vec3(.095,.054,.021)*bell((t-.02-.046*fan)/.063)*(.77+.21*fan+.28*glow);
        fin=mix(fin,joint,min(.91,1.12*stalk));
        fin+=vec3(.56,.33,.157)*bell(d/.006)*(.21+.52*glow);
        surf*=1.-.71*bell(max(d,0.)/.029)*bell(t/.25);
        surf=mix(surf,fin,inside(d,1.2*px));
    }
    surf*=.136+.864*z*z;
    surf+=vec3(.18,.42,.52)*pow(1.-z,3.)*(uLightMode==3?2.4:.58);
    return mix(water,surf,inside(abs(v)-1.,px));
}
void main(){
    phase=TAU*fract(uTime/3.);
    lightDir=normalize(vec3(-.53+.46*sin(phase),.48+.36*cos(phase),1.));
    if(uLightMode==2)lightDir=normalize(vec3(-1.,.35,.15));
    if(uLightMode==3)lightDir=normalize(vec3(.28,.84,-.58));
    float px=pixel()*(uCamMode==1?.4:1.);
    vec2 p=(gl_FragCoord.xy-.5*uResolution)*px;
    if(uCamMode==1)p+=vec2(-.54,.13);
    vec2 off=px*vec2(.25,-.19);
    vec3 c=.5*(flank(p-off,px)+flank(p+off,px));
    // Narkowicz ACES filmic approximation
    c=pow(clamp(c*(2.51*c+.03)/(c*(2.43*c+.59)+.14),0.,1.),vec3(.454545));
    if(uLightMode==1)c=vec3(dot(c,vec3(.2126,.7152,.0722)));
    fragColor=vec4(c,1.);
}

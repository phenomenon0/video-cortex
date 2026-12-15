#version 300 es
// 897 | Gliding diatoms
precision highp float;
precision highp int;
uniform vec2 uResolution;
uniform float uTime;
uniform float uOpen;
uniform int uLightMode;
uniform int uCamMode;
out vec4 fragColor;
const float TAU=6.2831853;
float t,px,focus;
vec3 key;
float hash(vec2 p){
    uvec2 q=uvec2(ivec2(p));
    uint n=q.x*1597334677u+q.y*3812015801u;
    n=(n^(n>>16))*2246822519u;
    n=(n^(n>>13))*3266489917u;
    return float(n^(n>>16))*2.3283064e-10;
}
float noise2(vec2 p){
    vec2 i=floor(p),f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash(i),hash(i+vec2(1,0)),f.x),
               mix(hash(i+vec2(0,1)),hash(i+1.),f.x),f.y);
}
float sq(float x){return x*x;}
float bell(float x){return exp2(-x*x);}
float line(float x,float width,float b){
    float inv=inversesqrt(width*width+b*b);
    return bell(x*inv)*width*inv;
}
mat2 axes(float a){float c=cos(a),s=sin(a);return mat2(c,-s,s,c);}
vec3 dust(vec2 p,float freq,float blur,float seed){
    vec2 v=p*freq+seed;
    vec2 i=floor(v);
    float h=hash(i),k=hash(i+31.);
    float r=length(fract(v)-.5+.43*(vec2(k,hash(i-12.))-.5)
                 +.046*vec2(cos(t+h*32.),sin(t+k*46.)));
    float w=blur*(.35+.65*h);
    return mix(vec3(.13,.52,.64),vec3(1.,.62,.22),smoothstep(.7,.96,k))
        *sq(h*h)*(.45*bell(r/w)+.37*bell((r-w*.75)/(.21*w)));
}
// Coordinates in valve space. A positive distance runs inwards from the mantle.
void valve(inout vec3 col,vec2 p,vec2 origin,float angle,vec2 size,float travel,
           float depth,float seed,float pigment,bool centric){
    mat2 R=axes(angle);
    vec2 q=R*(p-origin)-vec2(travel,0);
    float defocus=focus-depth+.31*q.x-.42*q.y;
    float b=px*.6+abs(defocus)*.009;
    float reach=.052+1.55*b;
    if(any(greaterThan(abs(q),size+reach)))return;
    vec2 v=q/size;
    float x=v.x;
    float rad=length(v);
    float curve=.54+.46*max(0.,1.-x*x);
    float rho=centric?rad:length(vec2(x,v.y/curve));
    // Convert implicit radius to distance along the local surface normal.
    vec2 grad=vec2(x*(1.+.92*sq(v.y/curve)/curve),v.y/sq(curve))/size;
    float d=centric?(1.-rho)*size.y:(1.-rho)*rho/max(length(grad),.01);
    if(rho<.4)d=mix(.6*size.y,d,smoothstep(.1,.4,rho));
    if(!centric){
        // Local osculating circle keeps defocused poles rounded.
        float cap=.31*size.y*size.y/size.x;
        float capD=cap-length(vec2(abs(q.x)-size.x+cap,q.y));
        d=mix(d,capD,smoothstep(.963,1.003,abs(x)));
    }
    float fade=smoothstep(-reach,-.65*reach,d);
    vec3 incident=col;
    if(d < -reach)return;
    float aa=b/size.y;
    vec2 N=R*key.xy;
    vec2 normal=normalize(grad+.00001);
    if(centric)normal=v/max(rad,.0001);
    float light=dot(N,normal);
    float n=noise2(q*22.+seed);
    // Unresolved distant valves retain only low-frequency pigment and mantle.
    if(abs(depth)>1.5){
        float mantle=line(d,.006,b);
        float lobes=centric?abs(rad-.58):abs(abs(v.y)-.33*curve);
        float mass=bell(lobes/(.18+aa))*smoothstep(-b,b,d);
        col+=fade*((.13+.68*light*light)*mantle*vec3(.31,.57,.67)
             +mass*(.12+.29*n)*vec3(.046,.13,.15)
             +vec3(.28,.104,.009)*mass*sq(n)*pigment*(1.-uOpen));
        return;
    }
    float m=noise2(q*76.+seed);
    float grain=noise2(q*318.+seed);
    float fine=bell(155.*b);
    grain=mix(.5,grain,fine);
    m=mix(.5,m,bell(86.*b));
    n=mix(.5,n,bell(29.*b));
    float spark=bell((light-.87)*10.)+bell((light+.96)*16.);
    float shine=(.28+1.1*sq(light)+spark*1.8)*(.27+1.3*n+.28*m);
    vec3 ice=mix(vec3(.09,.43,.63),vec3(.76,1.,.9),.45+.45*sin(8.*rho+4.*x+3.*n+seed));
    vec3 tint=mix(ice,vec3(1.,.68,.31),.6*smoothstep(.58,.9,n));
    float inside=smoothstep(-b,b,d);
    // The lower valve is displaced under the upper one by the tilt of the cell.
    float band=.012*(.86+.14*sin(t+seed));
    float offset=dot(normal,vec2(.37,-.93))*band;
    float lower=d+offset;
    float side=smoothstep(-b,b,lower)*(1.-inside);
    vec3 glass=mix(vec3(.07,.36,.42),vec3(.66,.73,.97),n);
    col*=1.-.49*side;
    col+=glass*(.38+.7*light*light)*(.14*side+
         .62*line(lower,.0017,b+.0007)+.23*line(d+.54*offset,.00083,b));
    col+=tint*shine*(.019*bell(d/.028)+.09*line(d,.007,b));
    // Subsurface ochre plates, granulation and vacuoles
    float axis=.014*sin(x*6.)+.009*x;
    float y=abs(v.y-axis);
    float tissue= .56*n+.31*m+.13*grain;
    float vac=length(vec2((x+.174)*3.65,v.y-.39))+.051*(m-.5);
    float vac2=length(vec2((x-.317)*4.1,v.y+.32))+.047*(m-.5);
    float oil=min(vac,(seed==19.?.78:1.45)*vac2);
    float edge=centric?abs(rad-.59)-.16:
        max(y/curve-.54,max(.19-y,.14+rho-.94));
    edge+=.53*(tissue-.5)+.083*sin(x*17.+seed);
    float body=(1.-smoothstep(-.065-aa*2.4,.065+aa*2.4,edge))*pigment*(1.-.87*uOpen);
    if(!centric)body*=smoothstep(.096-aa,.14+aa,oil);
    float fleck=bell((grain-.79)*6.)*bell(b*250.);
    vec3 gold=mix(vec3(.12,.035,.006),vec3(.99,.39,.029),sq(1.-m));
    gold+=vec3(.7,.46,.085)*(fleck*.65+line(edge,.021,aa)*.68);
    vec3 cell=mix(col*.36+ice*(.021+.041*n),gold*(.35+1.22*n),body);
    if(!centric){
        cell+=vec3(1.,.64,.17)*(.33*line(oil-.127,.012,aa)+.46*line(oil-.087,.008,aa));
        cell+=ice*.42*line(length(vec2((x+.16)*3.65,v.y-.432)),.031,aa);
    }
    float center=centric?rad:length(vec2(x*3.75,y));
    float clear= smoothstep(.16-aa,.27+aa,center);
    float seam=centric?rad:y;
    float field=clear*smoothstep(.045,.135,seam)*smoothstep(.048,.11,1.-rho);
    // Radiate striae. Offset alternate rows of areolae.
    float a=centric?atan(v.y,v.x==0.?.000001:v.x):0.;
    float u=centric?104.*a/TAU:
        55.*(x-.24*x*y+.051*x*x*x+.004*(n-.5)+.016*sin(9.*x)*y);
    float w=centric?rad*17.:y*14.+2.37*x*x+.22*m+.36*n;
    float pitch=centric?max(.0001,rad*size.x*TAU/104.):size.x/55.;
    float contrast=bell(b*3.1/pitch);
    float rib=cos(TAU*u);
    float detail=.074;
    if(contrast>.008 && field>0.){
        // Opposing highlights around recessed pores. Long costae divide the fans.
        float row=floor(u+.5);
        vec2 uv=vec2(u-row,fract(w+.5*row+.5)-.5);
        float span=hash(vec2(floor(u),seed));
        float costae=smoothstep(.75,.94,span);
        uv.x*=1.04+.27*m;
        float r=length(uv);
        float rim=r-(.269+.083*(grain-.5)+.051*(m-.5));
        float blur=b/pitch;
        float hole=1.-smoothstep(-blur,blur,rim);
        float bevel=dot(uv,vec2(N.x,N.y*sign(v.y)));
        float ridge=line(.5-abs(u-row),.057+.056*costae,blur);
        float lit=line(rim,.061,blur)*max(.0,.27-1.12*bevel);
        float facet=(.24+.55*m+.37*light*light)*(.32+.68*smoothstep(.13,.68,y+.21*n));
        if(centric)facet=.7;
        detail=mix(detail,facet*(1.3*lit+ridge*(.17+.29*costae)+.046),contrast);
        cell*=1.-.33*hole*field*contrast;
        cell+=vec3(.78,.55,.24)*field*lit*body*contrast*.29;
    }
    cell+=ice*field*detail;
    if(!centric){
        float end=abs(x);
        float raphe=v.y-axis-.036*sign(x)*bell((end-.042)*20.)-.046*bell((end-.941)*51.);
        float sl=smoothstep(.024,.045,end)*(1.-smoothstep(.94,.96,end));
        float knob=length(vec2((end-.043)*3.9,raphe));
        float rail=.021+.012*bell(end*12.)+.007*m;
        cell*=1.-.89*line(raphe,.019,aa)*sl;
        cell+=tint*(.24+.44*n)*(line(abs(raphe)-rail,.008,aa)*sl+
            .41*line(raphe+.061,.009,aa)*sl+.83*line(knob-.033,.014,aa));
        cell+=ice*(.27+.25*m)*line(center-.219-.02*n,.013,aa);
        cell+=vec3(1.,.82,.49)*line(center,.035,aa)*.2;
    }else{
        float rosette=cos(11.*a+rad*6.);
        cell+=ice*(.3+.21*rosette*contrast)*line(rad-.113,.029,aa);
        cell+=tint*.62*line(rad,.038,aa);
        cell+=ice*.31*line(rad-.24-.014*rosette*contrast,.009,aa);
        cell+=tint*(.15+.55*n)*(.5+.5*cos(13.*a)*contrast)*line(rad-.82,.025,aa);
    }
    cell+=ice*field*.24*line(rho-.857,.012,aa)*(.6+.4*rib*contrast);
    col=mix(col,cell,inside);
    // Paired silica lips with a recessed dark channel
    col*=1.-.7*line(d-.004,.002,b);
    col+=tint*shine*(.49*line(d,.00135,b)+.37*line(d-.007,.001,b)
        +.23*line(d+.003,.0007,b)+.16*line(d-.011,.002,b)*(.65+.35*rib*contrast));
    col+=vec3(1.,.92,.7)*spark*sq(m)*line(d-.001,.0018,b)*2.;
    float transmission=1./(1.+.32*abs(depth)+.09*depth*depth);
    col=mix(incident,col,transmission*fade);
}
void main(){
    t=TAU*(fract(uTime/3.)-.4);
    float zoom=uCamMode==1?2.5:1.;
    vec2 p=(gl_FragCoord.xy-.5*uResolution)/uResolution.y/zoom;
    px=1./(zoom*uResolution.y);
    float slide=.133*sin(t+.27);
    if(uCamMode==1)p+=vec2(.072,-.022)+slide*vec2(.88,.47);
    focus=.44-.44*cos(t);
    if(uCamMode==1)focus*=.15;
    key=vec3(normalize(uLightMode==2?vec2(.98,.16):vec2(-.55,.84)),1.);
    float fog=noise2(p*3.7+1.6)*.65+.24*noise2(p*10.)+.11*noise2(p*26.);
    vec3 col=vec3(.002,.006,.014)+vec3(.009,.066,.082)*sq(fog)*(1.1-p.x);
    if(uLightMode==3)col+=vec3(.045,.13,.16)*bell(length(p)*1.85);
    col+=.19*dust(p,4.,.155,8.)+.19*dust(p,11.,.09,16.)+.18*dust(p,32.,.058,4.);
    valve(col,p,vec2(.45,.41),-.97,vec2(.32,.061),.048*sin(t),3.3,41.,.35,false);
    valve(col,p,vec2(-.567,-.44),1.17,vec2(.39,.083),.08*cos(t),2.6,3.,.7,false);
    valve(col,p,vec2(-.51,.36),0.,vec2(.23),0.,2.,3.,.34,true);
    valve(col,p,vec2(.405,-.327),.06*sin(t),vec2(.195),.008*cos(t),.72,7.,.26,true);
    valve(col,p,vec2(-.106,.137),-.46+.012*cos(t),vec2(.435,.093),-.177*sin(t-.23),.88,13.,.83,false);
    valve(col,p,vec2(-.04,-.066),.516+.012*sin(t),vec2(.548,.134),slide,0.,19.,.94,false);
    valve(col,p,vec2(.02,-.581),.36,vec2(.46,.052),-.08*sin(t),-1.65,17.,.5,false);
    
    col*=1.05-.67*dot(p,p);
    if(uLightMode==2)col*=vec3(1.18,.76,.58);
    // Narkowicz ACES curve
    col=clamp((col*(2.51*col+.03))/(col*(2.43*col+.59)+.14),0.,1.);
    col=pow(max(col,vec3(.0006)),vec3(.45455));
    col+=(hash(gl_FragCoord.xy)-.5)*.021;
    if(uLightMode==1)col=vec3(dot(col,vec3(.2126,.7152,.0722)));
    fragColor=vec4(col,1.);
}
